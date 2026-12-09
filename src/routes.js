import crypto from 'node:crypto';
import express from 'express';
import { registerTeacherArchive, validScore } from './teacher-archive.js';
import rateLimit from 'express-rate-limit';
import { config } from './config.js';
import { pool, withConnection, withRequestContext } from './db.js';
import { createSession, destroySession, getSession, verifyPassword } from './security.js';
import { reconcileStudentProfile, studentProfile, studentWriteError, validateStudent, validStudentNo } from './student-profile.js';

export const router = express.Router();

const loginLimiter = rateLimit({
  skip: () => process.env.LOCAL_DEMO_UNLIMITED_LOGIN === 'true'
    && config.nodeEnv === 'development'
    && ['127.0.0.1', '::1'].includes(config.host),
  windowMs: 15 * 60 * 1000,
  limit: 10,
  standardHeaders: 'draft-8',
  legacyHeaders: false,
  message: { error: '登录尝试过于频繁，请稍后再试' }
});

function requestId(req) {
  return req.get('x-request-id')?.slice(0, 36) || crypto.randomUUID();
}

function clientIp(req) {
  return req.ip?.replace('::ffff:', '').slice(0, 45) ?? null;
}

function sendError(res, status, message, requestIdValue) {
  return res.status(status).json({ error: message, requestId: requestIdValue });
}

function clearAuthCookies(res) {
  const options = { httpOnly: true, sameSite: 'lax', path: '/' };
  res.clearCookie(config.cookieName, options);
  res.clearCookie(config.csrfCookieName, { sameSite: 'lax', path: '/' });
}

function setCsrfCookie(res, token) {
  res.cookie(config.csrfCookieName, token, {
    httpOnly: false,
    sameSite: 'lax',
    secure: config.nodeEnv === 'production',
    maxAge: config.sessionTtlMs,
    path: '/'
  });
}

function requireCsrf(req, res, next) {
  const cookieToken = req.cookies[config.csrfCookieName];
  const headerToken = req.get('x-csrf-token');
  if (!cookieToken || !headerToken || cookieToken.length !== headerToken.length) {
    return sendError(res, 403, '请求安全校验失败，请刷新页面后重试', req.requestId);
  }
  const matches = crypto.timingSafeEqual(Buffer.from(cookieToken), Buffer.from(headerToken));
  if (!matches) return sendError(res, 403, '请求安全校验失败，请刷新页面后重试', req.requestId);
  next();
}

async function requireAuth(req, res, next) {
  const session = getSession(req.cookies[config.cookieName]);
  if (!session) return sendError(res, 401, '请先登录', req.requestId);
  try {
    const [rows] = await pool.query(
      `SELECT user_id, username, user_role, Sno, teacher_no,
              is_active, failed_attempts, locked_until
       FROM UserAccount WHERE user_id = ? LIMIT 1`,
      [session.userId]
    );
    const account = rows[0];
    const locked = account?.locked_until && new Date(account.locked_until).getTime() > Date.now();
    if (!account || account.is_active !== 1 || locked) {
      destroySession(req.cookies[config.cookieName]);
      clearAuthCookies(res);
      return sendError(res, 401, '登录状态已失效，请重新登录', req.requestId);
    }
    session.user = account;
    req.user = account;
    req.session = session;
    if (req.cookies[config.csrfCookieName] !== session.csrfToken) setCsrfCookie(res, session.csrfToken);
    next();
  } catch (error) {
    console.error(`[${req.requestId}] session validation failed`, error);
    sendError(res, 503, '登录状态校验暂时不可用', req.requestId);
  }
}

function requireRole(...roles) {
  return (req, res, next) => {
    if (!req.user || !roles.includes(req.user.user_role)) {
      return sendError(res, 403, '当前账号没有执行该操作的权限', req.requestId);
    }
    next();
  };
}

function asPositiveInt(value) {
  if (typeof value === 'number') return Number.isSafeInteger(value) && value > 0 ? value : null;
  if (typeof value !== 'string' || !/^\d+$/.test(value)) return null;
  const parsed = Number(value);
  return Number.isSafeInteger(parsed) && parsed > 0 ? parsed : null;
}

function publicUser(user) {
  return {
    userId: user.user_id,
    username: user.username,
    role: user.user_role,
    studentNo: user.Sno,
    teacherNo: user.teacher_no
  };
}

async function recordAuthAudit({ account, requestId: requestIdValue, actionName, username, sourceIp, outcome }) {
  try {
    await withConnection(async (connection) => {
      await withRequestContext(connection, {
        userId: account?.user_id ?? null,
        requestId: requestIdValue,
        operatorName: username || 'UNKNOWN',
        sourceIp
      });
      await connection.query(
        `INSERT INTO AuditLog (actor_user_id, request_id, action_name, entity_name, record_key, before_data, after_data)
         VALUES (?, ?, ?, 'UserAccount', ?, NULL, ?)`,
        [account?.user_id ?? null, requestIdValue, actionName, username || 'UNKNOWN', JSON.stringify({ outcome, source_ip: sourceIp })]
      );
    });
  } catch (error) {
    console.error(`[${requestIdValue}] auth audit failed`, error);
  }
}

router.use((req, _res, next) => {
  req.requestId = requestId(req);
  next();
});

router.get('/health', async (req, res) => {
  try {
    const [rows] = await pool.query('SELECT VERSION() AS version, DATABASE() AS database_name');
    const response = { status: 'ok', requestId: req.requestId };
    if (config.nodeEnv !== 'production') response.database = rows[0];
    res.json(response);
  } catch (error) {
    res.status(503).json({ status: 'error', requestId: req.requestId, error: '数据库连接不可用' });
  }
});

router.post('/auth/login', loginLimiter, async (req, res) => {
  const username = typeof req.body?.username === 'string' ? req.body.username.trim() : '';
  const password = typeof req.body?.password === 'string' ? req.body.password : '';
  if (!username || !password || username.length > 80 || password.length > 200) {
    return sendError(res, 400, '请输入有效的账号和密码', req.requestId);
  }

  try {
    const [rows] = await pool.query(
      `SELECT user_id, username, password_hash, user_role, Sno, teacher_no,
              is_active, failed_attempts, locked_until
       FROM UserAccount WHERE username = ? LIMIT 1`,
      [username]
    );
    const account = rows[0];
    const locked = account?.locked_until && new Date(account.locked_until).getTime() > Date.now();
    let valid = false;
    if (account && account.is_active === 1 && !locked) {
      try {
        valid = await verifyPassword(account.password_hash, password);
      } catch (verificationError) {
        console.warn(`[${req.requestId}] invalid password hash for ${username}`, verificationError.message);
      }
    }

    if (!valid) {
      if (account && !locked) {
        await pool.query(
          `UPDATE UserAccount
           SET failed_attempts = LEAST(failed_attempts + 1, 20),
               locked_until = CASE WHEN failed_attempts + 1 >= 5 THEN DATE_ADD(CURRENT_TIMESTAMP(3), INTERVAL 15 MINUTE) ELSE locked_until END
           WHERE user_id = ?`,
          [account.user_id]
        );
      }
      await recordAuthAudit({
        account,
        requestId: req.requestId,
        actionName: 'LOGIN_FAILURE',
        username,
        sourceIp: clientIp(req),
        outcome: locked ? 'locked' : 'invalid_credentials'
      });
      return sendError(res, 401, '账号或密码错误', req.requestId);
    }

    await pool.query(
      `UPDATE UserAccount
       SET failed_attempts = 0, locked_until = NULL, last_login_at = CURRENT_TIMESTAMP(3), last_login_ip = INET6_ATON(?)
       WHERE user_id = ?`,
      [clientIp(req), account.user_id]
    );
    const token = createSession(account, { ip: clientIp(req), userAgent: req.get('user-agent') });
    res.cookie(config.cookieName, token, {
      httpOnly: true,
      sameSite: 'lax',
      secure: config.nodeEnv === 'production',
      maxAge: config.sessionTtlMs,
      path: '/'
    });
    const session = getSession(token);
    setCsrfCookie(res, session.csrfToken);
    await recordAuthAudit({
      account,
      requestId: req.requestId,
      actionName: 'LOGIN_SUCCESS',
      username: account.username,
      sourceIp: clientIp(req),
      outcome: 'success'
    });
    res.json({ user: publicUser(account), requestId: req.requestId });
  } catch (error) {
    console.error(`[${req.requestId}] login failed`, error);
    sendError(res, 500, '登录服务暂时不可用', req.requestId);
  }
});

router.post('/auth/logout', requireAuth, requireCsrf, async (req, res) => {
  await recordAuthAudit({
    account: req.user,
    requestId: req.requestId,
    actionName: 'LOGOUT',
    username: req.user.username,
    sourceIp: clientIp(req),
    outcome: 'success'
  });
  destroySession(req.cookies[config.cookieName]);
  clearAuthCookies(res);
  res.status(204).end();
});

router.get('/auth/me', requireAuth, (req, res) => {
  res.json({ user: publicUser(req.user), requestId: req.requestId });
});

router.get('/student/summary', requireAuth, requireRole('学生'), async (req, res) => {
  try {
    const data = await withConnection(async (connection) => {
      const [[studentRows], [transcriptRows], [availabilityRows]] = await Promise.all([
        connection.query(studentProfile + ' WHERE s.Sno = ?', [req.user.Sno]),
        connection.query(`SELECT term_name, term_code, Cno, Cname, Ccredit, score, grade_status FROM v_student_transcript WHERE Sno = ? ORDER BY term_code DESC, Cno`, [req.user.Sno]),
        connection.query(
          `SELECT v.offering_id, v.term_code, v.Cno, v.Cname, v.section_code, v.capacity,
                  v.enrolled_count, v.seats_left, v.offering_status,
                  sc.enrollment_status AS student_enrollment_status,
                  t.term_status, t.selection_start, t.selection_end,
                  (t.term_status = '选课中' AND CURRENT_TIMESTAMP(3) BETWEEN t.selection_start AND t.selection_end) AS selection_open
           FROM v_offering_availability v
           JOIN Term t ON t.term_code = v.term_code
           LEFT JOIN SC sc ON sc.offering_id = v.offering_id AND sc.Sno = ?
           WHERE v.offering_status = '开放'
           ORDER BY v.term_code DESC, v.Cno, v.section_code`,
          [req.user.Sno]
        )
      ]);
      return { student: studentRows[0] ?? null, transcript: transcriptRows, offerings: availabilityRows };
    });
    res.json({ ...data, requestId: req.requestId });
  } catch (error) {
    console.error(`[${req.requestId}] student summary failed`, error);
    sendError(res, 500, '学生数据加载失败', req.requestId);
  }
});

router.post('/student/enroll', requireAuth, requireCsrf, requireRole('学生'), async (req, res) => {
  const offeringId = asPositiveInt(req.body?.offeringId);
  if (!offeringId) return sendError(res, 400, '教学班编号无效', req.requestId);
  try {
    const result = await withConnection(async (connection) => {
      await withRequestContext(connection, {
        userId: req.user.user_id,
        requestId: req.requestId,
        operatorName: req.user.username,
        sourceIp: clientIp(req)
      });
      const [sets] = await connection.query('CALL sp_enroll_student_strict(?, ?, ?)', [req.user.Sno, offeringId, req.user.username]);
      return sets?.[0]?.[0] ?? null;
    });
    res.json({ result, requestId: req.requestId });
  } catch (error) {
    console.error(`[${req.requestId}] enrollment failed`, error);
    sendError(res, error.sqlState === '45000' ? 409 : 500, error.sqlMessage || '选课失败', req.requestId);
  }
});

router.post('/student/drop', requireAuth, requireCsrf, requireRole('学生'), async (req, res) => {
  const offeringId = asPositiveInt(req.body?.offeringId);
  if (!offeringId) return sendError(res, 400, '教学班编号无效', req.requestId);
  try {
    const result = await withConnection(async (connection) => {
      await withRequestContext(connection, {
        userId: req.user.user_id,
        requestId: req.requestId,
        operatorName: req.user.username,
        sourceIp: clientIp(req)
      });
      const [sets] = await connection.query('CALL sp_drop_student_strict(?, ?, ?)', [req.user.Sno, offeringId, req.user.username]);
      return sets?.[0]?.[0] ?? null;
    });
    res.json({ result, requestId: req.requestId });
  } catch (error) {
    console.error(`[${req.requestId}] drop failed`, error);
    sendError(res, error.sqlState === '45000' ? 409 : 500, error.sqlMessage || '退选失败', req.requestId);
  }
});

router.get('/teacher/offerings', requireAuth, requireRole('教师'), async (req, res) => {
  try {
    const data = await withConnection(async (connection) => {
      const [offerings] = await connection.query(
        `SELECT co.offering_id, co.term_code, co.Cno, c.Cname, co.section_code,
                co.capacity, co.offering_status, v.enrolled_count, v.seats_left
         FROM OfferingTeacher ot
         JOIN CourseOffering co ON co.offering_id = ot.offering_id
         JOIN Course c ON c.Cno = co.Cno
         JOIN v_offering_availability v ON v.offering_id = co.offering_id
         WHERE ot.teacher_no = ? ORDER BY co.term_code DESC, co.Cno, co.section_code`,
        [req.user.teacher_no]
      );
      return { offerings };
    });
    res.json({ ...data, requestId: req.requestId });
  } catch (error) {
    console.error(`[${req.requestId}] teacher offerings failed`, error);
    sendError(res, 500, '教师数据加载失败', req.requestId);
  }
});

router.get('/teacher/offerings/:offeringId/roster', requireAuth, requireRole('教师'), async (req, res) => {
  const offeringId = asPositiveInt(req.params.offeringId);
  if (!offeringId) return sendError(res, 400, '教学班编号无效', req.requestId);
  try {
    const [rows] = await pool.query(
      `SELECT sc.Sno, s.Sname, sc.enrollment_status, sc.score, sc.grade_status, sc.grade_version
       FROM SC sc JOIN Student s ON s.Sno = sc.Sno
       WHERE sc.offering_id = ? AND EXISTS (
         SELECT 1 FROM OfferingTeacher ot WHERE ot.offering_id = sc.offering_id AND ot.teacher_no = ?
       ) ORDER BY sc.Sno`,
      [offeringId, req.user.teacher_no]
    );
    res.json({ roster: rows, requestId: req.requestId });
  } catch (error) {
    console.error(`[${req.requestId}] roster failed`, error);
    sendError(res, 500, '花名册加载失败', req.requestId);
  }
});

router.post('/teacher/grade', requireAuth, requireCsrf, requireRole('教师'), async (req, res) => {
  const offeringId = asPositiveInt(req.body?.offeringId);
  const rawScore = req.body?.score;
  const score = typeof rawScore === 'number' ? rawScore : Number.NaN;
  const sno = typeof req.body?.Sno === 'string' ? req.body.Sno.trim() : '';
  if (!offeringId || !/^[0-9]{8,13}$/.test(sno) || !validScore(score)) {
    return sendError(res, 400, '成绩数据无效', req.requestId);
  }
  try {
    const result = await withConnection(async (connection) => {
      const [allowed] = await connection.query(
        `SELECT 1 FROM OfferingTeacher WHERE offering_id = ? AND teacher_no = ? LIMIT 1`,
        [offeringId, req.user.teacher_no]
      );
      if (!allowed.length) {
        const error = new Error('当前教师未被分配到该教学班');
        error.sqlState = '45000';
        throw error;
      }
      await withRequestContext(connection, {
        userId: req.user.user_id,
        requestId: req.requestId,
        operatorName: req.user.username,
        sourceIp: clientIp(req)
      });
      const [sets] = await connection.query(
        'CALL sp_publish_grade_strict(?, ?, ?, ?, ?)',
        [sno, offeringId, req.user.teacher_no, score, req.user.username]
      );
      return sets?.[0]?.[0] ?? null;
    });
    res.json({ result, requestId: req.requestId });
  } catch (error) {
    console.error(`[${req.requestId}] publish grade failed`, error);
    sendError(res, error.sqlState === '45000' ? 409 : 500, error.sqlMessage || error.message || '成绩发布失败', req.requestId);
  }
});

router.get('/admin/students', requireAuth, requireRole('院系教务', '校级教务', '系统运维'), async (req, res) => {
  const keyword = typeof req.query.keyword === 'string' ? req.query.keyword.trim().slice(0, 80) : '';
  try {
    const [[students], [departments], [[calendar]]] = await Promise.all([
      pool.query(studentProfile + `
        WHERE (? = '' OR s.Sno LIKE CONCAT('%', ?, '%') OR s.Sname LIKE CONCAT('%', ?, '%'))
        ORDER BY s.Sno LIMIT 200`, [keyword, keyword, keyword]),
      pool.query('SELECT dept_id, dept_name FROM Department WHERE is_active = 1 ORDER BY dept_id'),
      pool.query("SELECT DATE_FORMAT(CURRENT_DATE, '%Y-%m-%d') AS asOfDate")
    ]);
    res.json({ students, departments, asOfDate: calendar.asOfDate, requestId: req.requestId });
  } catch (error) {
    console.error(`[${req.requestId}] admin students failed`, error);
    sendError(res, 500, '学生列表加载失败', req.requestId);
  }
});

router.post('/admin/students', requireAuth, requireCsrf, requireRole('院系教务', '校级教务', '系统运维'), async (req, res) => {
  const Sno = req.body?.Sno;
  try {
    const changes = validateStudent(req.body, true);
    await withConnection(async (connection) => {
      await withRequestContext(connection, { userId: req.user.user_id, requestId: req.requestId, operatorName: req.user.username, sourceIp: clientIp(req) });
      await connection.beginTransaction();
      try {
        await reconcileStudentProfile(connection, changes);
        await connection.query('INSERT INTO Student SET ?', [{ Sno, ...changes }]);
        const [[after]] = await connection.execute(studentProfile + ' WHERE s.Sno = ?', [Sno]);
        await connection.query(
          `INSERT INTO AuditLog (actor_user_id, request_id, action_name, entity_name, record_key, before_data, after_data)
           VALUES (?, ?, 'CREATE', 'Student', ?, NULL, ?)`,
          [req.user.user_id, req.requestId, Sno, JSON.stringify(after)]
        );
        await connection.commit();
      } catch (error) {
        await connection.rollback();
        throw error;
      }
    });
    res.status(201).json({ Sno, requestId: req.requestId });
  } catch (error) {
    console.error(`[${req.requestId}] create student failed`, error);
    sendError(res, ...studentWriteError(error), req.requestId);
  }
});

router.patch('/admin/students/:Sno', requireAuth, requireCsrf, requireRole('院系教务', '校级教务', '系统运维'), async (req, res) => {
  const Sno = req.params.Sno;
  if (!validStudentNo(Sno)) return sendError(res, 400, '输入不符合要求：学号必须为 8–13 位数字', req.requestId);
  try {
    const changes = validateStudent(req.body);
    const result = await withConnection(async (connection) => {
      await withRequestContext(connection, {
        userId: req.user.user_id,
        requestId: req.requestId,
        operatorName: req.user.username,
        sourceIp: clientIp(req)
      });
      await connection.beginTransaction();
      try {
        const [beforeRows] = await connection.query(
          studentProfile + ' WHERE s.Sno = ? FOR UPDATE OF s',
          [Sno]
        );
        if (!beforeRows.length) {
          await connection.rollback();
          return { affectedRows: 0 };
        }
        await reconcileStudentProfile(connection, changes, beforeRows[0]);
        await connection.query('UPDATE Student SET ? WHERE Sno = ?', [changes, Sno]);
        const [afterRows] = await connection.query(
          studentProfile + ' WHERE s.Sno = ?',
          [Sno]
        );
        await connection.query(
          `INSERT INTO AuditLog (actor_user_id, request_id, action_name, entity_name, record_key, before_data, after_data)
           VALUES (?, ?, 'UPDATE', 'Student', ?, ?, ?)`,
          [req.user.user_id, req.requestId, Sno, JSON.stringify(beforeRows[0]), JSON.stringify(afterRows[0])]
        );
        await connection.commit();
        return { affectedRows: 1 };
      } catch (error) {
        await connection.rollback();
        throw error;
      }
    });
    if (!result.affectedRows) return sendError(res, 404, '学生不存在', req.requestId);
    res.json({ updated: true, requestId: req.requestId });
  } catch (error) {
    console.error(`[${req.requestId}] update student failed`, error);
    sendError(res, ...studentWriteError(error), req.requestId);
  }
});

router.delete('/admin/students/:Sno', requireAuth, requireCsrf, requireRole('校级教务', '系统运维'), async (req, res) => {
  if (!validStudentNo(req.params.Sno)) return sendError(res, 400, '输入不符合要求：学号必须为 8–13 位数字', req.requestId);
  try {
    const result = await withConnection(async (connection) => {
      await withRequestContext(connection, {
        userId: req.user.user_id,
        requestId: req.requestId,
        operatorName: req.user.username,
        sourceIp: clientIp(req)
      });
      await connection.beginTransaction();
      try {
        const [beforeRows] = await connection.query(
          studentProfile + ' WHERE s.Sno = ? FOR UPDATE OF s',
          [req.params.Sno]
        );
        if (!beforeRows.length) {
          await connection.rollback();
          return { affectedRows: 0 };
        }
        const [deleteResult] = await connection.query('DELETE FROM Student WHERE Sno = ?', [req.params.Sno]);
        await connection.query(
          `INSERT INTO AuditLog (actor_user_id, request_id, action_name, entity_name, record_key, before_data, after_data)
           VALUES (?, ?, 'DELETE', 'Student', ?, ?, NULL)`,
          [req.user.user_id, req.requestId, req.params.Sno, JSON.stringify(beforeRows[0])]
        );
        await connection.commit();
        return deleteResult;
      } catch (error) {
        await connection.rollback();
        throw error;
      }
    });
    if (!result.affectedRows) return sendError(res, 404, '学生不存在', req.requestId);
    res.status(204).end();
  } catch (error) {
    console.error(`[${req.requestId}] delete student failed`, error);
    sendError(res, ...studentWriteError(error), req.requestId);
  }
});

router.get('/audit/recent', requireAuth, requireRole('校级教务', '系统运维'), async (req, res) => {
  try {
    const [rows] = await pool.query(
      `SELECT log_id, actor_user_id, request_id, action_name, entity_name, record_key, created_at, entry_hash
       FROM AuditLog ORDER BY log_id DESC LIMIT 100`
    );
    res.json({ logs: rows, requestId: req.requestId });
  } catch (error) {
    console.error(`[${req.requestId}] audit failed`, error);
    sendError(res, 500, '审计日志加载失败', req.requestId);
  }
});

export { requireAuth, requireRole };

registerTeacherArchive(router, { requireAuth, requireRole, requireCsrf, asPositiveInt, clientIp, sendError });
