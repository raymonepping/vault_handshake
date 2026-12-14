// server/lib/pglog.ts: one PostgreSQL jsonlog line in, at most one event out.
// Only Vault's generated users (v-...) are the story; the console's own
// observer user and local sessions are ignored. jsonlog puts application_name
// in its own field on most lines; "connection authorized" has it only in the
// message, cut short (measured 2026-12-14), so runs link on the other lines
// and by username.
import type { HsEvent } from './events.ts';

interface PgLine {
  timestamp?: string;
  user?: string;
  dbname?: string;
  pid?: number;
  error_severity?: string;
  message?: string;
  application_name?: string;
  statement?: string;
  session_id?: string;
  line_num?: number;
}

const STORY_USER = /^v-[a-z0-9-]*-tier[123]-/i;

export function runOf(appName?: string, message?: string): string | undefined {
  const m = /handshake:(hs-\d{14}-[0-9a-f]{4})/.exec(`${appName ?? ''} ${message ?? ''}`);
  return m?.[1];
}

export function parsePgLine(raw: string): HsEvent | null {
  let l: PgLine;
  try {
    l = JSON.parse(raw);
  } catch {
    return null;
  }
  const user = l.user ?? /user=(\S+)/.exec(l.message ?? '')?.[1];
  if (!user || !STORY_USER.test(user)) return null;
  const run = runOf(l.application_name, l.message);
  const base = {
    id: `pg:${l.session_id ?? l.pid}:${l.line_num ?? 0}`,
    at: l.timestamp ? new Date(l.timestamp.replace(' ', 'T').replace(/ UTC$/, 'Z')).toISOString() : new Date().toISOString(),
    source: 'postgres-log' as const,
    lane: 'postgres' as const,
    actor: user,
    run,
    detail: { user, pid: l.pid, application_name: l.application_name },
  };
  const msg = l.message ?? '';
  if (msg.startsWith('connection authorized')) {
    return { ...base, kind: 'machine', title_engineer: `connection authorized: user=${user} database=${l.dbname ?? 'marigold'} (TLS)`, title_executive: `The short-lived user connected to the database` };
  }
  if (msg.startsWith('disconnection')) {
    return { ...base, kind: 'done', title_engineer: `disconnection: user=${user} ${/session time: \S+/.exec(msg)?.[0] ?? ''}`.trim(), title_executive: `The short-lived user left the database` };
  }
  if (l.error_severity === 'ERROR' && /permission denied|must be owner/.test(msg)) {
    return {
      ...base,
      kind: 'refusal',
      title_engineer: `ERROR: ${msg}`,
      title_executive: /must be owner/.test(msg) ? `The database refused: this user may not drop a table` : `The database refused: this user may not touch that table`,
      detail: { ...base.detail, layer: 'postgres-grant', said: msg },
    };
  }
  return null;
}
