// server/lib/sessions.ts: server-side sessions (memory). The browser holds an
// opaque id; the person's Keycloak tokens stay here. Idle timeout and an
// absolute maximum; sign-out deletes the row. A console restart signs
// everyone out: fail closed.
import { randomToken } from './pkce.ts';

export interface Session {
  id: string;
  person: string;
  name: string;
  groups: string[];
  created: number;
  seen: number;
}

export class Sessions {
  private rows = new Map<string, Session>();
  private readonly idleMs: number;
  private readonly maxMs: number;

  constructor(idleMs: number, maxMs: number) {
    this.idleMs = idleMs;
    this.maxMs = maxMs;
  }

  create(s: Omit<Session, 'id' | 'created' | 'seen'>): Session {
    const now = Date.now();
    // Abandoned sessions go here, not only when someone touches them again.
    for (const [id, row] of this.rows) if (now - row.seen > this.idleMs || now - row.created > this.maxMs) this.rows.delete(id);
    const row = { ...s, id: randomToken(32), created: now, seen: now };
    this.rows.set(row.id, row);
    return row;
  }

  get(id?: string | null): Session | null {
    if (!id) return null;
    const row = this.rows.get(id);
    if (!row) return null;
    const now = Date.now();
    if (now - row.seen > this.idleMs || now - row.created > this.maxMs) {
      this.rows.delete(id);
      return null;
    }
    row.seen = now;
    return row;
  }

  destroy(id?: string | null): Session | null {
    if (!id) return null;
    const row = this.rows.get(id) ?? null;
    this.rows.delete(id);
    return row;
  }
}
