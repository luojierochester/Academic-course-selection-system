import crypto from 'node:crypto';
import argon2 from 'argon2';
import { config } from './config.js';

const sessions = new Map();

function sessionKey(token) {
  return crypto.createHmac('sha256', config.sessionSecret).update(token).digest('hex');
}

function removeExpiredSessions() {
  const now = Date.now();
  for (const [token, session] of sessions) {
    if (session.expiresAt <= now) sessions.delete(token);
  }
}

export async function hashPassword(password) {
  return argon2.hash(password, {
    type: argon2.argon2id,
    memoryCost: 19456,
    timeCost: 2,
    parallelism: 1
  });
}

export async function verifyPassword(hash, password) {
  if (!hash || hash.startsWith('{REPLACE_')) return false;
  return argon2.verify(hash, password);
}

export function createSession(user, metadata = {}) {
  removeExpiredSessions();
  const token = crypto.randomBytes(32).toString('base64url');
  sessions.set(sessionKey(token), {
    userId: user.user_id,
    user,
    csrfToken: crypto.randomBytes(32).toString('base64url'),
    createdAt: Date.now(),
    expiresAt: Date.now() + config.sessionTtlMs,
    ip: metadata.ip ?? null,
    userAgent: metadata.userAgent ?? null
  });
  return token;
}

export function getSession(token) {
  if (!token) return null;
  const session = sessions.get(sessionKey(token));
  if (!session || session.expiresAt <= Date.now()) {
    sessions.delete(sessionKey(token));
    return null;
  }
  return session;
}

export function destroySession(token) {
  if (token) sessions.delete(sessionKey(token));
}

export function sessionCount() {
  removeExpiredSessions();
  return sessions.size;
}
