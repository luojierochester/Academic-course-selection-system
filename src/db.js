import mysql from 'mysql2/promise';
import { config } from './config.js';

export const pool = mysql.createPool({
  host: config.db.host,
  port: config.db.port,
  user: config.db.user,
  password: config.db.password,
  database: config.db.database,
  waitForConnections: true,
  connectionLimit: config.db.connectionLimit,
  queueLimit: 0,
  charset: 'utf8mb4',
  timezone: 'Z',
  namedPlaceholders: false,
  decimalNumbers: true
});

export async function withConnection(work) {
  const connection = await pool.getConnection();
  try {
    await connection.query("SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci");
    return await work(connection);
  } finally {
    connection.release();
  }
}

export async function withRequestContext(connection, { userId = null, requestId, operatorName, sourceIp }) {
  await connection.query(
    'SET @edu_exp3_actor_user_id = ?, @edu_exp3_request_id = ?, @edu_exp3_operator_name = ?, @edu_exp3_source_ip = ?',
    [userId, requestId, operatorName ?? 'APPLICATION', sourceIp ?? null]
  );
}

export async function healthCheck() {
  return withConnection(async (connection) => {
    const [rows] = await connection.query('SELECT VERSION() AS version, DATABASE() AS database_name');
    return rows[0];
  });
}
