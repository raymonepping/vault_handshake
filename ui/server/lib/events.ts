// server/lib/events.ts: the one event shape the screen draws (D19), and a
// small hub: a ring of recent events for a late subscriber, live fan-out for
// the open SSE streams. Every event comes from a real source; nothing here
// invents one.

export type Lane = 'person' | 'keycloak' | 'vault' | 'approvers' | 'postgres';
export type Kind = 'human' | 'machine' | 'refusal' | 'done';
export type Source = 'vault-audit' | 'postgres-log' | 'postgres' | 'run-file' | 'console';

export interface Link {
  rule: string;
  value: string;
}

export interface HsEvent {
  id: string;
  at: string;
  source: Source;
  lane: Lane;
  kind: Kind;
  actor: string;
  title_engineer: string;
  title_executive: string;
  detail?: Record<string, unknown>;
  run?: string;
  links?: Link[];
}

type Listener = (e: HsEvent) => void;

export class Hub {
  private ring: HsEvent[] = [];
  private seen = new Set<string>();
  private listeners = new Set<Listener>();
  private readonly size: number;

  constructor(size = 600) {
    this.size = size;
  }

  publish(e: HsEvent): boolean {
    if (this.seen.has(e.id)) return false;
    this.seen.add(e.id);
    this.ring.push(e);
    if (this.ring.length > this.size) {
      const old = this.ring.shift();
      if (old) this.seen.delete(old.id);
    }
    for (const l of this.listeners) l(e);
    return true;
  }

  recent(): HsEvent[] {
    return [...this.ring];
  }

  subscribe(l: Listener): () => void {
    this.listeners.add(l);
    return () => this.listeners.delete(l);
  }

  listenerCount(): number {
    return this.listeners.size;
  }
}
