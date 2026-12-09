import path from 'node:path';
import { fileURLToPath } from 'node:url';
import express from 'express';
import cookieParser from 'cookie-parser';
import helmet from 'helmet';
import { config } from './config.js';
import { pool, healthCheck } from './db.js';
import { router } from './routes.js';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const app = express();

app.disable('x-powered-by');
app.set('trust proxy', process.env.TRUST_PROXY === 'true');
app.use(helmet({ contentSecurityPolicy: false }));
app.use(express.json({ limit: '32kb' }));
app.use(cookieParser());
app.use(express.static(path.join(__dirname, '..', 'public'), {
  index: 'index.html',
  extensions: ['html']
}));
app.use('/api', router);

app.use((req, res) => {
  res.status(404).json({ error: '请求资源不存在', requestId: req.requestId ?? null });
});

app.use((error, req, res, _next) => {
  console.error(`[${req.requestId ?? 'unknown'}] unhandled error`, error);
  res.status(500).json({ error: '服务器内部错误', requestId: req.requestId ?? null });
});

let server;

async function start() {
  const database = await healthCheck();
  const host = config.host;
  server = app.listen(config.port, host, () => {
    console.log(`edu-exp3 application listening on ${host}:${config.port}`);
    console.log(`database=${database.database_name} version=${database.version}`);
  });
}

async function shutdown(signal) {
  console.log(`${signal} received, shutting down`);
  if (server) {
    await new Promise((resolve) => server.close(resolve));
  }
  await pool.end();
  process.exit(0);
}

process.once('SIGINT', () => { void shutdown('SIGINT'); });
process.once('SIGTERM', () => { void shutdown('SIGTERM'); });

start().catch(async (error) => {
  console.error('Application startup failed', error);
  await pool.end();
  process.exitCode = 1;
});

export { app };
