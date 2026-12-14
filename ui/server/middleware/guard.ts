// server/middleware/guard.ts: closed by default for /api. A session is needed
// for everything except health and the sign-in round trip; a write must come
// from this console's own origin (no cross-site writes); the sign-in routes
// are rate limited per client address.
const OPEN = new Set(['/api/healthz', '/api/auth/login', '/api/auth/callback']);
const buckets = new Map<string, { n: number; reset: number }>();

function limited(key: string, max: number, windowMs: number) {
  const now = Date.now();
  const b = buckets.get(key);
  if (!b || now > b.reset) {
    buckets.set(key, { n: 1, reset: now + windowMs });
    return false;
  }
  b.n += 1;
  return b.n > max;
}

export default defineEventHandler((event) => {
  const path = event.path.split('?')[0];
  if (!path.startsWith('/api/')) return;
  if (path.startsWith('/api/auth/') || path.includes('/login') || path.startsWith('/api/runner/hand/')) {
    const ip = getRequestIP(event) ?? 'unknown';
    if (limited(`auth:${ip}`, 30, 60_000)) throw createError({ statusCode: 429, statusMessage: 'too many sign-in attempts; wait a minute' });
  }
  if (event.method !== 'GET' && event.method !== 'HEAD') {
    const site = getRequestHeader(event, 'sec-fetch-site');
    const origin = getRequestHeader(event, 'origin');
    if ((site && site !== 'same-origin') || (origin && !cfg.origins.includes(origin))) {
      throw createError({ statusCode: 403, statusMessage: 'cross-site write refused' });
    }
  }
  if (OPEN.has(path)) return;
  if (!currentSession(event)) throw createError({ statusCode: 401, statusMessage: 'sign in first' });
});
