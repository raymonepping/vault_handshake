// server/utils/evidence.ts: what a receipt needs from each source, read on
// demand (a receipt may be asked for long after the run, so the in-memory
// stream is not enough): the audit lines that carry the run's lease id or an
// approval, the PostgreSQL log lines of its user, its change_log row.
import { readFileSync } from 'node:fs';
import type { AuditEntry, PgSession, ChangeRow } from '../lib/receipt.ts';
import { personOf } from '../lib/audit.ts';

export function auditFor(lease?: string): AuditEntry[] {
  const out: AuditEntry[] = [];
  for (const { path } of cfg.auditLogs) {
    let text = '';
    try {
      text = readFileSync(path, 'utf8');
    } catch {
      continue;
    }
    for (const line of text.split('\n')) {
      // Approvals, every collect of a handshake (an interception is someone
      // else's), and the run's own lease.
      if (!line || !(line.includes('control-group/authorize') || line.includes('sys/wrapping/unwrap') || (lease && line.includes(lease)))) continue;
      try {
        const l = JSON.parse(line);
        if (l.type !== 'response' || l.error || l.request?.namespace?.path !== `${cfg.namespace}/`) continue;
        out.push({
          type: l.type,
          time: l.time,
          path: l.request.path,
          lease_id: l.response?.secret?.lease_id,
          person: personOf(l.auth?.display_name)?.person,
        });
      } catch {
        /* a partial line at the end of a file */
      }
    }
  }
  return out;
}

export function pgFor(user?: string): PgSession[] {
  if (!user) return [];
  let text = '';
  try {
    text = readFileSync(cfg.pgLog, 'utf8');
  } catch {
    return [];
  }
  return text
    .split('\n')
    .filter((l) => l.includes(user))
    .flatMap((l) => {
      try {
        const j = JSON.parse(l);
        return j.user === user ? [{ user, at: j.timestamp, message: j.message, application_name: j.application_name }] : [];
      } catch {
        return [];
      }
    });
}

export async function changeFor(run: string): Promise<ChangeRow | null> {
  const rows = await observe<ChangeRow>(
    'SELECT at, table_name, row_key, old_row, new_row, db_user, application_name FROM ops.change_log WHERE application_name = $1 ORDER BY id DESC LIMIT 1',
    [`handshake:${run}`],
  );
  return rows[0] ?? null;
}
