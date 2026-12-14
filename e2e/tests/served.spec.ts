// What the console serves without a browser: headers, and its guards closed by default.
import { test, expect } from '@playwright/test';
import { served } from '../helpers/env';

test('the shell carries a CSP without unsafe-inline scripts', async () => {
  const r = await served('/');
  const csp = String(r.headers['content-security-policy']);
  expect(csp).toContain("frame-ancestors 'none'");
  expect(csp).toMatch(/script-src 'self'( 'sha256-[^']+')+/);
  expect(csp).not.toMatch(/script-src[^;]*unsafe-inline/);
  expect(r.headers['strict-transport-security']).toBeTruthy();
});

test('the API is closed without a session, and refuses cross-site writes', async () => {
  expect((await served('/api/me')).status).toBe(401);
  expect((await served('/api/events')).status).toBe(401);
  expect((await served('/api/runs')).status).toBe(401);
  expect((await served('/api/healthz')).status).toBe(200);
  expect((await served('/api/auth/logout', { method: 'POST', headers: { Origin: 'https://evil.example' } })).status).toBe(403);
});
