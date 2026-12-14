// server/lib/pkce.ts: Authorization Code + PKCE (S256) helpers, and the
// single-use login states (presenter sign-in and approver seats), bound to
// the browser that started them. A state lives 10 minutes and is used once.
import { createHash, randomBytes } from 'node:crypto';

export const randomToken = (bytes = 32): string => randomBytes(bytes).toString('base64url');
export const pkceChallenge = (verifier: string): string => createHash('sha256').update(verifier).digest('base64url');

export function decodeJwt(token: string): Record<string, unknown> {
  const part = token.split('.')[1] ?? '';
  return JSON.parse(Buffer.from(part, 'base64url').toString('utf8'));
}

export interface LoginState {
  kind: 'presenter' | 'seat' | 'hand';
  verifier: string;
  nonce: string;
  origin: string;
  sid?: string; // seats: the presenter session that asked
  run?: string;
  person?: string;
  action?: string; // a hand: the make target to start once the requester is signed in
  created: number;
}

export class StateStore {
  private states = new Map<string, LoginState>();
  private readonly ttlMs: number;

  constructor(ttlMs = 10 * 60 * 1000) {
    this.ttlMs = ttlMs;
  }

  put(s: Omit<LoginState, 'created'>): string {
    this.sweep();
    const key = randomToken(24);
    this.states.set(key, { ...s, created: Date.now() });
    return key;
  }

  // Single use: a second callback with the same state finds nothing.
  take(key: string): LoginState | null {
    const s = this.states.get(key);
    this.states.delete(key);
    if (!s || Date.now() - s.created > this.ttlMs) return null;
    return s;
  }

  private sweep() {
    const now = Date.now();
    for (const [k, s] of this.states) if (now - s.created > this.ttlMs) this.states.delete(k);
  }
}
