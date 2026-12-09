import { pool } from './db.js';

export function validScore(value) {
  return typeof value === 'number' && value >= 0 && value <= 100
    && /^\d+(?:\.\d{1,2})?$/.test(String(value));
}

export function registerTeacherArchive(router, { requireAuth, requireRole, requireCsrf, asPositiveInt, clientIp, sendError }) {
  const schoolAdmin = [requireAuth, requireRole('校级教务')];
  const teacherPath = '/admin/teachers/:teacherNo';
  const offeringPath = teacherPath + '/offerings/:offeringId';

  router.get('/admin/teachers', ...schoolAdmin, async (req, res) => {
    const keyword = typeof req.query.keyword === 'string' ? req.query.keyword.trim().slice(0, 80) : '';
    try {
      const [teachers] = await pool.query(
        `SELECT t.teacher_no, t.teacher_name, t.teacher_status, d.dept_id, d.dept_name,
                (SELECT COUNT(*) FROM OfferingTeacher ot WHERE ot.teacher_no = t.teacher_no) AS offering_count
         FROM Teacher t JOIN Department d ON d.dept_id = t.dept_id
         WHERE ? = '' OR LOCATE(?, t.teacher_no) > 0 OR LOCATE(?, t.teacher_name) > 0 OR LOCATE(?, d.dept_name) > 0
         ORDER BY t.teacher_no`, [keyword, keyword, keyword, keyword]);
      res.json({ teachers, requestId: req.requestId });
    } catch (error) {
      console.error(`[${req.requestId}] teacher directory failed`, error.code);
      sendError(res, 500, '教师档案加载失败', req.requestId);
    }
  });

  router.get(teacherPath + '/offerings', ...schoolAdmin, async (req, res) => {
    try {
      const [rows] = await pool.query(
        `SELECT co.offering_id, co.term_code, tm.term_name, co.Cno, c.Cname, co.section_code, co.offering_status,
                (SELECT COUNT(*) FROM SC sc WHERE sc.offering_id = co.offering_id
                   AND sc.enrollment_status IN ('在读', '完成')) AS enrolled_count
         FROM Teacher t LEFT JOIN OfferingTeacher ot ON ot.teacher_no = t.teacher_no
         LEFT JOIN CourseOffering co ON co.offering_id = ot.offering_id
         LEFT JOIN Course c ON c.Cno = co.Cno LEFT JOIN Term tm ON tm.term_code = co.term_code
         WHERE t.teacher_no = ? ORDER BY co.term_code DESC, co.Cno, co.section_code`, [req.params.teacherNo]);
      if (!rows.length) return sendError(res, 404, '教师不存在', req.requestId);
      res.json({ offerings: rows.filter(row => row.offering_id !== null), requestId: req.requestId });
    } catch (error) {
      console.error(`[${req.requestId}] archived offerings failed`, error.code);
      sendError(res, 500, '授课记录加载失败', req.requestId);
    }
  });

  router.get(offeringPath + '/roster', ...schoolAdmin, async (req, res) => {
    const offeringId = asPositiveInt(req.params.offeringId);
    if (!offeringId) return sendError(res, 400, '教学班编号无效', req.requestId);
    try {
      const [rows] = await pool.query(
        `SELECT sc.Sno, s.Sname, sc.enrollment_status, sc.score, sc.grade_status, sc.grade_version
         FROM OfferingTeacher ot LEFT JOIN SC sc ON sc.offering_id = ot.offering_id
         LEFT JOIN Student s ON s.Sno = sc.Sno
         WHERE ot.teacher_no = ? AND ot.offering_id = ? ORDER BY sc.Sno`, [req.params.teacherNo, offeringId]);
      if (!rows.length) return sendError(res, 404, '该教师没有此教学班', req.requestId);
      res.json({ roster: rows.filter(row => row.Sno !== null), requestId: req.requestId });
    } catch (error) {
      console.error(`[${req.requestId}] archived roster failed`, error.code);
      sendError(res, 500, '学生成绩加载失败', req.requestId);
    }
  });

  router.patch(offeringPath + '/grades/:Sno', ...schoolAdmin, requireCsrf, async (req, res) => {
    const offeringId = asPositiveInt(req.params.offeringId);
    const { score, gradeVersion } = req.body ?? {};
    if (!offeringId || !/^[0-9]{8,13}$/.test(req.params.Sno) || req.params.teacherNo.length > 20) {
      return sendError(res, 400, '教学班、教师编号或学号无效', req.requestId);
    }
    if (!validScore(score)) return sendError(res, 400, '成绩须为 0 至 100 的数字，最多两位小数', req.requestId);
    if (!Number.isInteger(gradeVersion) || gradeVersion < 0 || gradeVersion > 4294967295) {
      return sendError(res, 400, '成绩版本无效，请刷新花名册', req.requestId);
    }
    try {
      const [sets] = await pool.query('CALL sp_admin_save_grade(?, ?, ?, ?, ?, ?, ?, ?)', [
        req.user.user_id, req.requestId, clientIp(req), req.params.teacherNo, offeringId, req.params.Sno,
        String(score), gradeVersion
      ]);
      res.json({ grade: sets[0][0], requestId: req.requestId });
    } catch (error) {
      const status = { 30101: 403, 30102: 404, 30103: 409, 30104: 409, 30105: 400 }[error.errno];
      if (status) return sendError(res, status, error.sqlMessage, req.requestId);
      console.error(`[${req.requestId}] admin grade failed`, error.code);
      sendError(res, 500, '成绩保存失败', req.requestId);
    }
  });
}
