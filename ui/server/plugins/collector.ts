// server/plugins/collector.ts: turns the sources into events (D19), from the
// moment the console starts:
//   Vault audit (three nodes)  tailed every 500 ms  -> lib/audit.ts
//   PostgreSQL jsonlog         tailed every 500 ms  -> lib/pglog.ts
//   pg_roles, grants, change_log (observer)  every 1 s
//   run files (Ansible)        every 1 s
// and keeps the approvers' kept tokens only as long as their approval is
// needed. Nothing here invents an event: each one cites its source.
import { Tail } from '../lib/tail.ts';
import { parseAuditLine } from '../lib/audit.ts';
import { parsePgLine } from '../lib/pglog.ts';
import type { HsEvent } from '../lib/events.ts';

export interface Ghost {
  username: string;
  group: string;
  tier: number;
  sessions: number;
  valid_until: string | null;
}
export const live: { ghosts: Ghost[]; lastChangeId: number; runs: Record<string, string>; started: string; errors: Record<string, string> } = {
  ghosts: [],
  lastChangeId: -1,
  runs: {},
  started: new Date().toISOString(),
  errors: {},
};

const TIER_GROUP: Record<string, number> = { ops_flags_writer: 1, ops_fares_writer: 2, ops_payout_writer: 3 };

function publish(e: HsEvent | null) {
  if (e) hub.publish(e);
}

async function pollPostgres() {
  const rows = await observe<{ username: string; grp: string; valid_until: string | null; sessions: string }>(
    `SELECT u.rolname AS username, g.rolname AS grp, u.rolvaliduntil AS valid_until,
            (SELECT count(*) FROM pg_stat_activity a WHERE a.usename = u.rolname) AS sessions
       FROM pg_roles u JOIN pg_auth_members m ON m.member = u.oid JOIN pg_roles g ON g.oid = m.roleid
      WHERE u.rolcanlogin AND g.rolname = ANY($1)`,
    [Object.keys(TIER_GROUP)],
  );
  const next: Ghost[] = rows.map((r) => ({ username: r.username, group: r.grp, tier: TIER_GROUP[r.grp], sessions: Number(r.sessions), valid_until: r.valid_until }));
  const before = new Set(live.ghosts.map((g) => g.username));
  const now = new Set(next.map((g) => g.username));
  const at = new Date().toISOString();
  for (const g of next) {
    if (!before.has(g.username)) {
      publish({ id: `ghost:+${g.username}`, at, source: 'postgres', lane: 'postgres', kind: 'machine', actor: g.username,
        title_engineer: `pg_roles: ${g.username} exists (member of ${g.group})`, title_executive: `A short-lived database user appeared`, detail: { ...g } });
    }
  }
  for (const g of live.ghosts) {
    if (!now.has(g.username)) {
      publish({ id: `ghost:-${g.username}`, at, source: 'postgres', lane: 'postgres', kind: 'done', actor: g.username,
        title_engineer: `pg_roles: ${g.username} is gone`, title_executive: `The short-lived user dissolved`, detail: { ...g } });
    }
  }
  live.ghosts = next;

  if (live.lastChangeId < 0) {
    const [m] = await observe<{ max: string | null }>('SELECT max(id) AS max FROM ops.change_log');
    live.lastChangeId = Number(m?.max ?? 0);
    return;
  }
  const changes = await observe<{ id: string; at: string; table_name: string; row_key: string; old_row: Record<string, unknown>; new_row: Record<string, unknown>; db_user: string; application_name: string }>(
    'SELECT id, at, table_name, row_key, old_row, new_row, db_user, application_name FROM ops.change_log WHERE id > $1 ORDER BY id',
    [live.lastChangeId],
  );
  const story = getStory();
  for (const c of changes) {
    live.lastChangeId = Math.max(live.lastChangeId, Number(c.id));
    const tier = story.tiers.find((t) => t.table === c.table_name);
    const col = tier?.column ?? '';
    const run = /handshake:(hs-\d{14}-[0-9a-f]{4})/.exec(c.application_name)?.[1];
    publish({ id: `change:${c.id}`, at: new Date(c.at).toISOString(), source: 'postgres', lane: 'postgres', kind: 'machine', actor: c.db_user, run,
      title_engineer: `ops.${c.table_name} (${c.row_key}): ${col} ${JSON.stringify(c.old_row[col])} -> ${JSON.stringify(c.new_row[col])} by ${c.db_user}`,
      title_executive: `The database changed ${c.table_name.replace('_', ' ')}: ${String(c.old_row[col])} became ${String(c.new_row[col])}`,
      detail: { table: c.table_name, key: c.row_key, column: col, before: c.old_row[col], after: c.new_row[col], db_user: c.db_user, application_name: c.application_name },
      links: run ? [{ rule: 'application_name', value: c.application_name }] : [] });
  }
}

function pollRuns() {
  for (const f of listRunFiles()) {
    const key = `${f.name}@${f.mtime}`;
    if (live.runs[f.name] === key) continue;
    live.runs[f.name] = key;
    if (f.name.startsWith('rf-')) {
      const r = readRefusals(f.name);
      if (!r) continue;
      for (const x of r.refusals) {
        const lane = x.layer.startsWith('postgres') ? 'postgres' : x.id === 'R7' || x.id === 'R5' ? 'approvers' : 'vault';
        publish({ id: `refusal:${f.name}:${x.id}`, at: r.at, source: 'run-file', lane, kind: x.status === 200 ? 'machine' : 'refusal', actor: x.who,
          title_engineer: `${x.id}: HTTP ${x.status} ${x.answer}`, title_executive: `${x.id}: refused at the ${x.layer} layer`, detail: { ...x } });
      }
      continue;
    }
    const run = readRun(f.name.replace(/\.json$/, ''));
    if (!run) continue;
    if (run.at.requested) {
      publish({ id: `run:${run.run}:requested`, at: run.at.requested, source: 'run-file', lane: 'person', kind: 'human', actor: run.requester, run: run.run,
        title_engineer: `ansible-playbook tier${run.tier}: ${run.requester} asks for database/creds/${run.db_role}`,
        title_executive: `${run.requester} asks to change ${run.table.replace('_', ' ')} (${run.name.toLowerCase()})`, detail: { tier: run.tier, door: run.door } });
    }
    if (run.status === 'done' || run.status === 'failed') {
      publish({ id: `run:${run.run}:${run.status}`, at: run.at.revoked ?? new Date().toISOString(), source: 'run-file', lane: 'person', kind: run.status === 'done' ? 'done' : 'refusal',
        actor: run.requester, run: run.run, title_engineer: `run ${run.run}: ${run.status}, lease revoked`,
        title_executive: run.status === 'done' ? `Done: the change is made and the credential is gone` : `The run failed; its credential was revoked`, detail: { tier: run.tier } });
    }
  }
}

// Revoke an approver's kept token once its run has collected (or failed), or
// once the request has expired.
async function sweepKept() {
  for (const [run, people] of keptApprovals) {
    const r = readRun(run);
    const finished = !r || ['issued', 'changed', 'done', 'failed', 'expired', 'intercepted'].includes(r.status);
    for (const [person, k] of people) {
      if (!finished && Date.now() < k.until) continue;
      const a = await vault.call(k.token, 'POST', 'auth/token/revoke-self').catch(() => null);
      log('seat.token_revoked', { run, person, status: a?.status ?? 0 });
      people.delete(person);
    }
    if (people.size === 0) keptApprovals.delete(run);
  }
}

export default defineNitroPlugin(() => {
  const tails = cfg.auditLogs.map((a) => ({ node: a.node, tail: new Tail(a.path) }));
  const pgTail = new Tail(cfg.pgLog);
  const guard = async (name: string, fn: () => unknown) => {
    try {
      await fn();
      delete live.errors[name];
    } catch (e) {
      if (live.errors[name] !== (e as Error).message) log('collector.error', { source: name, error: (e as Error).message });
      live.errors[name] = (e as Error).message;
    }
  };
  setInterval(() => {
    for (const { node, tail } of tails) for (const l of tail.read()) publish(parseAuditLine(l, node, cfg.namespace));
    for (const l of pgTail.read()) publish(parsePgLine(l));
  }, 500).unref();
  let busy = false;
  setInterval(async () => {
    if (busy) return;
    busy = true;
    await guard('postgres', pollPostgres);
    await guard('runs', pollRuns);
    await guard('kept', sweepKept);
    busy = false;
  }, 1000).unref();
  log('collector.started', { audit: tails.map((t) => t.node), pg: cfg.pgLog });
});
