import 'dotenv/config';

const asInt = (value, fallback) => {
  const parsed = Number.parseInt(value ?? '', 10);
  return Number.isFinite(parsed) ? parsed : fallback;
};

export const config = Object.freeze({
  nodeEnv: process.env.NODE_ENV ?? 'development',
  host: process.env.APP_HOST ?? '127.0.0.1',
  port: asInt(process.env.PORT, 3000),
  db: {
    host: process.env.DB_HOST ?? '127.0.0.1',
    port: asInt(process.env.DB_PORT, 3306),
    user: process.env.DB_USER ?? 'root',
    password: process.env.DB_PASSWORD ?? '',
    database: process.env.DB_NAME ?? 'edu_exp3_lab',
    connectionLimit: asInt(process.env.DB_POOL_SIZE, 8)
  },
  sessionTtlMs: asInt(process.env.SESSION_TTL_MS, 8 * 60 * 60 * 1000),
  cookieName: process.env.COOKIE_NAME ?? 'edu_exp3_session',
  csrfCookieName: process.env.CSRF_COOKIE_NAME ?? 'edu_exp3_csrf',
  sessionSecret: process.env.SESSION_SECRET ?? 'development-only-session-secret'
});

if (config.nodeEnv === 'production' && !process.env.SESSION_SECRET) {
  throw new Error('SESSION_SECRET must be configured in production');
}
