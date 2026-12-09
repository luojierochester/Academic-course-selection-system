export const studentProfile = `
  SELECT s.Sno, s.Sname, s.Ssex, s.student_status, s.dept_id, d.dept_name, s.class_id, s.email,
         DATE_FORMAT(s.birth_date, '%Y-%m-%d') AS birth_date,
         s.birth_date IS NOT NULL AS age_from_birth_date,
         CAST(COALESCE(TIMESTAMPDIFF(YEAR, s.birth_date, CURRENT_DATE), s.reported_age) AS SIGNED) AS age
  FROM Student s JOIN Department d ON d.dept_id = s.dept_id`;

export const validStudentNo = (value) => typeof value === 'string'
  && value.length >= 8 && value.length <= 13 && !/[^0-9]/.test(value);

function invalid(message) {
  throw Object.assign(new Error('输入不符合要求：' + message), { status: 400 });
}

export function validateStudent(body, creating = false) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) invalid('请填写学生档案');
  if (creating && !validStudentNo(body.Sno)) invalid('学号必须为 8–13 位数字');
  if (!creating && Object.hasOwn(body, 'Sno')) invalid('学号不可修改');
  const changes = {};
  if (creating || Object.hasOwn(body, 'Sname')) {
    if (typeof body.Sname !== 'string' || !body.Sname.trim() || [...body.Sname.trim()].length > 50) invalid('姓名须为 1–50 个字符');
    changes.Sname = body.Sname.trim();
  }
  if (Object.hasOwn(body, 'Ssex')) {
    if (!['男', '女', '其他', '未说明'].includes(body.Ssex)) invalid('请选择有效的性别');
    changes.Ssex = body.Ssex;
  }
  if (Object.hasOwn(body, 'student_status')) {
    if (!['在读', '休学', '毕业', '离校'].includes(body.student_status)) invalid('请选择有效的学籍状态');
    changes.student_status = body.student_status;
  }
  if (Object.hasOwn(body, 'email')) {
    if (body.email !== null && (typeof body.email !== 'string' || body.email.length > 120)) invalid('邮箱格式无效');
    changes.email = body.email?.trim() || null;
  }
  if (creating || Object.hasOwn(body, 'deptId')) {
    const id = body.deptId;
    if (!((typeof id === 'number' || (typeof id === 'string' && id && !/[^0-9]/.test(id)))
        && Number.isSafeInteger(Number(id)) && Number(id) > 0)) invalid('请选择有效的在用院系');
    changes.dept_id = Number(id);
  }
  if (creating || Object.hasOwn(body, 'age')) {
    if (!Number.isInteger(body.age) || body.age < 18 || body.age > 30) invalid('年龄必须为 18–30 岁的整数');
    changes.reported_age = body.age;
  }
  if (Object.hasOwn(body, 'birthDate')) {
    if (typeof body.birthDate !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(body.birthDate)) invalid('出生日期格式无效');
    const parsed = new Date(body.birthDate + 'T00:00:00Z');
    if (Number.isNaN(parsed.getTime()) || parsed.toISOString().slice(0, 10) !== body.birthDate) invalid('出生日期不存在');
    changes.birth_date = body.birthDate;
  }
  if (!Object.keys(changes).length) invalid('请选择需要修改的字段');
  return changes;
}

export async function reconcileStudentProfile(connection, changes, before) {
  if (changes.birth_date || (before?.birth_date && 'reported_age' in changes)) {
    const birthDate = changes.birth_date || before.birth_date;
    const [[{ age }]] = await connection.execute('SELECT TIMESTAMPDIFF(YEAR, ?, CURRENT_DATE) AS age', [birthDate]);
    if (age < 18 || age > 30) invalid('出生日期对应的年龄须为 18–30 岁');
    if ('reported_age' in changes && changes.reported_age !== age) invalid('年龄与出生日期不符，请核对出生日期');
    changes.reported_age = null;
  }
  if (before && changes.dept_id && changes.dept_id !== before.dept_id && before.class_id !== null) {
    changes.class_id = null;
  }
}

export function studentWriteError(error) {
  if (error.status === 400) return [400, error.message];
  if (error.sqlState === '45000') return [400, error.sqlMessage];
  if (error.code === 'ER_DUP_ENTRY') return [409, '学号或联系邮箱已被使用'];
  if (error.code === 'ER_ROW_IS_REFERENCED_2') return [409, '该学生已有选课、账号或其他关联记录，无法删除'];
  if (error.code === 'ER_NO_REFERENCED_ROW_2') return [400, '输入不符合要求：请选择有效的院系'];
  return [500, '学生档案暂时无法保存'];
}
