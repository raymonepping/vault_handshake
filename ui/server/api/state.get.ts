// GET /api/state[?tier=N]: what the screen draws besides the stream. The
// ghost credential (pg_roles, and its lease from Vault's lease lookup), the
// blast radius (has_table_privilege on the eight tables, for the live user if
// one exists, else for the tier's group role, and it says which), the latest
// run and refusals, and which sources answer.
import { live } from '../plugins/collector.ts';

const PRIVS = ['SELECT', 'UPDATE', 'DELETE', 'TRUNCATE'];

export default defineEventHandler(async (event) => {
  const story = getStory();
  const runs = listRunFiles().filter((f) => f.name.startsWith('hs-')).map((f) => readRun(f.name.replace(/\.json$/, ''))).filter(Boolean);
  const latest = runs.at(-1) ?? null;
  const tierN = Number(getQuery(event).tier ?? latest?.tier ?? 1);
  const tier = story.tiers.find((t) => t.tier === tierN) ?? story.tiers[0];
  const ghost = live.ghosts.find((g) => g.tier === tier.tier) ?? null;
  const groupRole = { 1: 'ops_flags_writer', 2: 'ops_fares_writer', 3: 'ops_payout_writer' }[tier.tier as 1 | 2 | 3];
  const subject = ghost?.username ?? groupRole;

  let blast: { table: string; privileges: string[] }[] = [];
  let blastError = '';
  try {
    const rows = await observe<{ t: string; p: string; ok: boolean }>(
      `SELECT t, p, has_table_privilege($1, 'ops.' || t, p) AS ok FROM unnest($2::text[]) t, unnest($3::text[]) p`,
      [subject, story.tables, PRIVS],
    );
    blast = story.tables.map((t) => ({ table: t, privileges: rows.filter((r) => r.t === t && r.ok).map((r) => r.p) }));
  } catch (e) {
    blastError = (e as Error).message;
  }

  let lease: { ttl: number; total: number; expire_time: string } | null = null;
  const active = runs.filter((r) => r!.tier === tier.tier && r!.lease_id && ['issued', 'changed'].includes(r!.status)).at(-1);
  if (active?.lease_id) {
    const a = await vault.call(consoleToken(), 'PUT', 'sys/leases/lookup', { lease_id: active.lease_id }).catch(() => null);
    // total: the lease's full length as Vault issued it (the run file), so the
    // bar needs no copy of VHS_CRED_TTL.
    if (a?.status === 200) lease = { ttl: a.body.data.ttl, total: Number(active.lease_seconds) || a.body.data.ttl, expire_time: a.body.data.expire_time };
  }

  const rf = listRunFiles().filter((f) => f.name.startsWith('rf-')).at(-1);
  return {
    company: story.company,
    quorum_ttl: cfg.quorumTtl,
    tier: { tier: tier.tier, name: tier.name, approver_group: tier.approver_group, approvals: tier.approvals, db_role: tier.db_role, table: tier.table, says: tier.says },
    tiers: story.tiers.map((t) => ({ tier: t.tier, name: t.name, approvals: t.approvals, approver_group: t.approver_group })),
    people: Object.fromEntries(Object.entries(story.people).map(([k, p]) => [k, { name: p.name, groups: p.groups }])),
    latest,
    ghost: ghost ? { ...ghost, lease, run: active?.run ?? null } : null,
    blast: { subject, kind: ghost ? 'live user' : 'group role (no user exists right now)', tables: blast, error: blastError || undefined },
    refusals: rf ? readRefusals(rf.name) : null,
    sources: { errors: live.errors, started: live.started, listeners: hub.listenerCount(), kept_approvals: [...keptApprovals.values()].reduce((n, m) => n + m.size, 0) },
  };
});
