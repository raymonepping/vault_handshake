// server/utils/observer.ts: the console's read-only view of PostgreSQL. Its
// credential comes from Vault like everyone else's (database/creds/observer,
// D3 of input 03): no static password anywhere. The lease is renewed at half
// its TTL and the credential re-issued when renewal fails.
import pg from 'pg';
import { readFileSync } from 'node:fs';

interface Held {
  pool: pg.Pool;
  lease: string;
  ttl: number;
  issued: number;
  username: string;
}
let held: Held | null = null;
let pending: Promise<Held> | null = null;

async function issue(): Promise<Held> {
  const a = await vault.call(consoleToken(), 'GET', 'database/creds/observer');
  if (a.status !== 200) throw new Error(`observer credential: HTTP ${a.status} ${a.said}`);
  const { username, password } = a.body.data;
  const pool = new pg.Pool({
    host: cfg.pgHost,
    port: 5432,
    database: 'marigold',
    user: username,
    password,
    ssl: { ca: readFileSync(cfg.caFile, 'utf8'), servername: 'postgres' },
    application_name: 'handshake:console',
    max: 2,
    idleTimeoutMillis: 10_000,
    connectionTimeoutMillis: 5_000,
  });
  // A revoked user's session is terminated: without a listener the process dies.
  pool.on('error', (e) => log('observer.pool_error', { error: e.message }));
  log('observer.issued', { username, lease_seconds: a.body.lease_duration });
  return { pool, lease: a.body.lease_id, ttl: a.body.lease_duration, issued: Date.now(), username };
}

async function current(): Promise<Held> {
  if (held && Date.now() - held.issued < (held.ttl * 1000) / 2) return held;
  if (held) {
    const r = await vault.call(consoleToken(), 'PUT', 'sys/leases/renew', { lease_id: held.lease, increment: held.ttl });
    if (r.status === 200) {
      held.issued = Date.now();
      return held;
    }
    log('observer.renew_failed', { status: r.status, said: r.said });
    const old = held;
    held = null;
    old.pool.end().catch(() => {});
  }
  pending ??= issue().finally(() => {
    pending = null;
  });
  held = await pending;
  return held;
}

export async function observe<T = any>(sql: string, params: unknown[] = []): Promise<T[]> {
  const h = await current();
  try {
    return (await h.pool.query(sql, params)).rows as T[];
  } catch (e) {
    // A dropped user (expired lease) means a new credential on the next call.
    if (/password authentication failed|role .* does not exist|terminating connection/.test((e as Error).message)) {
      held = null;
      h.pool.end().catch(() => {});
    }
    throw e;
  }
}

export const observerUser = () => held?.username;
