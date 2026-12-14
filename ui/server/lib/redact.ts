// server/lib/redact.ts: the last guard before anything leaves the server.
// Events are built from chosen fields only; this walk removes what must never
// reach a browser even if a builder slips: secret-named keys, Vault tokens,
// JWTs, HMAC strings presented as if they were values, private keys.

const SECRET_KEYS = /^(token|client_token|password|secret|client_secret|wrapping_token|access_token|refresh_token|id_token|jwt|x-vault-token|authorization|cookie)$/i;
const TOKEN_SHAPES: RegExp[] = [
  /\bhv[sbr]\.[A-Za-z0-9_-]{20,}/g, // Vault service, batch, recovery tokens
  /\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}/g, // JWTs
  /-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----/g,
];

export function redactString(s: string): string {
  let out = s;
  for (const re of TOKEN_SHAPES) out = out.replace(re, '[redacted]');
  return out;
}

export function redact<T>(value: T): T {
  if (typeof value === 'string') return redactString(value) as T;
  if (Array.isArray(value)) return value.map((v) => redact(v)) as T;
  if (value && typeof value === 'object') {
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(value as Record<string, unknown>)) {
      if (SECRET_KEYS.test(k)) continue;
      out[k] = redact(v);
    }
    return out as T;
  }
  return value;
}

// An HMAC'd audit value is evidence that something was there, never the
// thing itself: show it as such.
export const isHmac = (v: unknown): boolean => typeof v === 'string' && v.startsWith('hmac-sha256:');
