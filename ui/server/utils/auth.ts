// server/utils/auth.ts: the presenter's session cookie, the origin check for
// writes, Keycloak's endpoints (Authorization Code + PKCE, confidential client
// handshake-console) and the console's own origin. The issuer is the same
// string inside and outside the network (D12), so one URL serves both the
// browser redirect and the server-side code exchange.
import type { H3Event } from 'h3';
import { decodeJwt } from '../lib/pkce.ts';

export const SID = 'hs_sid';

export function originOf(event: H3Event): string {
  const host = getRequestHeader(event, 'host') ?? '';
  const o = `https://${host}`;
  return cfg.origins.includes(o) ? o : cfg.origins[0];
}

export function currentSession(event: H3Event) {
  return sessions.get(getCookie(event, SID));
}

export function requireSession(event: H3Event) {
  const s = currentSession(event);
  if (!s) throw createError({ statusCode: 401, statusMessage: 'sign in first' });
  return s;
}

// Lax, not Strict: the return from Keycloak (another site, keycloak.localhost)
// is a top-level GET that must carry the session for a seat to bind to it.
// Writes are refused cross-site by the guard (Origin, Sec-Fetch-Site).
export function setSessionCookie(event: H3Event, id: string) {
  setCookie(event, SID, id, { httpOnly: true, secure: true, sameSite: 'lax', path: '/', maxAge: cfg.sessionMax });
}

export function authorizeUrl(state: string, challenge: string, nonce: string, origin: string, extra: Record<string, string> = {}) {
  const q = new URLSearchParams({
    client_id: cfg.clientId,
    response_type: 'code',
    scope: 'openid',
    redirect_uri: `${origin}/api/auth/callback`,
    state,
    nonce,
    code_challenge: challenge,
    code_challenge_method: 'S256',
    ...extra,
  });
  return `${cfg.issuer}/protocol/openid-connect/auth?${q}`;
}

export async function exchangeCode(code: string, verifier: string, origin: string) {
  const ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), 8000);
  try {
    const res = await fetch(`${cfg.issuer}/protocol/openid-connect/token`, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        grant_type: 'authorization_code',
        code,
        code_verifier: verifier,
        redirect_uri: `${origin}/api/auth/callback`,
        client_id: cfg.clientId,
        client_secret: secretFile(cfg.clientSecretFile),
      }),
      signal: ctl.signal,
    });
    const json = (await res.json().catch(() => ({}))) as Record<string, any>;
    if (!res.ok) throw createError({ statusCode: 401, statusMessage: `Keycloak: ${json.error ?? res.status}` });
    return json as { access_token: string; id_token: string; refresh_token?: string };
  } finally {
    clearTimeout(timer);
  }
}

// End the Keycloak session this sign-in created, server side (back-channel
// logout with the refresh token). The console needs Keycloak only to prove
// who someone is at that moment; leaving the session open would make the
// next approver seat re-authenticate the same person instead of the seat's
// (Keycloak ignores login_hint while a session exists; found in prompt 07).
export async function endKeycloakSession(refreshToken?: string) {
  if (!refreshToken) return;
  const ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), 8000);
  try {
    await fetch(`${cfg.issuer}/protocol/openid-connect/logout`, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ client_id: cfg.clientId, client_secret: secretFile(cfg.clientSecretFile), refresh_token: refreshToken }),
      signal: ctl.signal,
    });
  } catch {
    log('keycloak.logout_failed', {});
  } finally {
    clearTimeout(timer);
  }
}

// Claims we may know about. The ID token's nonce must be the one we sent.
export function claimsOf(tokens: { access_token: string; id_token: string }, nonce: string) {
  const id = decodeJwt(tokens.id_token);
  if (id.nonce !== nonce) throw createError({ statusCode: 401, statusMessage: 'nonce mismatch' });
  if (id.iss !== cfg.issuer) throw createError({ statusCode: 401, statusMessage: 'issuer mismatch' });
  const at = decodeJwt(tokens.access_token);
  return {
    person: String(at.preferred_username ?? id.preferred_username ?? ''),
    name: String(id.name ?? at.preferred_username ?? ''),
    groups: (Array.isArray(at.groups) ? at.groups : []) as string[],
  };
}
