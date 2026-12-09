import { pool } from '../src/db.js';
import { hashPassword } from '../src/security.js';

const accounts = [
  { username: 'student.2024001001', role: '学生', envName: 'DEMO_STUDENT_PASSWORD' },
  { username: 'teacher.T1001', role: '教师', envName: 'DEMO_TEACHER_PASSWORD' },
  { username: 'academic_admin', role: '校级教务', envName: 'DEMO_ACADEMIC_PASSWORD' }
];

function validatePassword(password) {
  return typeof password === 'string'
    && password.length >= 12
    && password.length <= 200
    && /[A-Za-z]/.test(password)
    && /\d/.test(password);
}

function readPasswords() {
  const values = {};
  for (const account of accounts) {
    const password = process.env[account.envName];
    if (!password) throw new Error(`${account.envName} must be provided; passwords are accepted through environment variables only`);
    if (!validatePassword(password)) {
      throw new Error(`${account.envName} must be 12-200 characters and contain letters and digits`);
    }
    values[account.username] = password;
  }
  return values;
}

async function main() {
  const passwords = readPasswords();
  const connection = await pool.getConnection();
  try {
    await connection.beginTransaction();
    for (const account of accounts) {
      const passwordHash = await hashPassword(passwords[account.username]);
      const [result] = await connection.query(
        `UPDATE UserAccount
         SET password_hash = ?, password_changed_at = CURRENT_TIMESTAMP(3),
             failed_attempts = 0, locked_until = NULL, is_active = 1
         WHERE username = ? AND user_role = ?`,
        [passwordHash, account.username, account.role]
      );
      if (result.affectedRows !== 1) {
        throw new Error(`account not found or role mismatch: ${account.username}`);
      }
    }
    await connection.commit();
    console.log('demo account password hashes updated successfully');
  } catch (error) {
    await connection.rollback();
    throw error;
  } finally {
    connection.release();
    await pool.end();
  }
}

main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
