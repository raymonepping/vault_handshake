// server/plugins/csp.ts: a Content-Security-Policy for the SPA shell with no
// 'unsafe-inline' for scripts. Nuxt's shell carries small inline scripts
// (its runtime config); each one is hashed into script-src as the page is
// rendered, so only those exact scripts run. Styles allow inline attributes
// (Vue's :style bindings); no third-party origin is allowed anywhere.
import { createHash } from 'node:crypto';

const INLINE = /<script(?![^>]*\bsrc=)([^>]*)>([\s\S]*?)<\/script>/g;

export default defineNitroPlugin((nitro) => {
  nitro.hooks.hook('render:response', (response) => {
    const html = typeof response.body === 'string' ? response.body : '';
    const hashes = [...html.matchAll(INLINE)]
      .filter((m) => !/type="application\/json"/.test(m[1]) && m[2].trim().length > 0)
      .map((m) => `'sha256-${createHash('sha256').update(m[2]).digest('base64')}'`);
    response.headers = {
      ...response.headers,
      'content-security-policy': [
        "default-src 'self'",
        `script-src 'self' ${hashes.join(' ')}`.trim(),
        "style-src 'self' 'unsafe-inline'",
        "img-src 'self' data:",
        "font-src 'self'",
        "connect-src 'self'",
        "frame-ancestors 'none'",
        "base-uri 'none'",
        "form-action 'self'",
        "object-src 'none'",
      ].join('; '),
    };
  });
});
