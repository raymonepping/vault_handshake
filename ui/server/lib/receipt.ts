// server/lib/receipt.ts: the receipt (D15, D19). Three sources that do not
// know each other, joined by identifiers each one records, every link named
// with its rule and its state. A missing link is shown as missing, never
// guessed.
//   run file (Ansible)      run id, requester, accessor, lease id, username, rows
//   Vault audit             the lease issued and revoked, the approvals
//   PostgreSQL              the user's sessions (jsonlog), the change (change_log)

export interface RunFile {
  run: string;
  tier: number;
  name: string;
  requester: string;
  door?: string;
  db_role: string;
  table: string;
  approver_group?: string | null;
  approvals_needed?: number;
  approvers?: string[];
  status: string;
  accessor?: string;
  username?: string;
  lease_id?: string;
  lease_seconds?: number;
  before?: Record<string, unknown>;
  after?: Record<string, unknown>;
  refusals?: { id: string; layer: string; answer: string }[];
  at: Record<string, string>;
}

export interface AuditEntry {
  type: string;
  time: string;
  path: string;
  lease_id?: string;
  person?: string;
}

export interface PgSession {
  user: string;
  at: string;
  message: string;
  application_name?: string | null;
}

export interface ChangeRow {
  at: string;
  table_name: string;
  row_key: string;
  old_row: Record<string, unknown>;
  new_row: Record<string, unknown>;
  db_user: string;
  application_name: string;
}

export interface ReceiptLink {
  rule: string;
  from: string;
  to: string;
  state: 'matched' | 'missing';
  evidence?: string;
}

export interface Receipt {
  run: string;
  headline: string;
  status: string;
  requested_by: string;
  approved_by: string[];
  approvals_from_vault: string[];
  credential: { username?: string; role: string; issued_at?: string; revoked_at?: string; lived_seconds?: number };
  change?: { table: string; key: string; before: unknown; after: unknown; by: string; at: string };
  refusals: { id: string; layer: string; answer: string }[];
  // An intercepted run: the other unwrap of its approved handshake.
  interception?: { at: string; lease_id: string; by: string };
  links: ReceiptLink[];
}

const secs = (a?: string, b?: string) =>
  a && b ? Math.max(0, Math.round((Date.parse(b) - Date.parse(a)) / 1000)) : undefined;

export function buildReceipt(run: RunFile, audit: AuditEntry[], pg: PgSession[], change: ChangeRow | null, column: string): Receipt {
  const lease = run.lease_id;
  const issued = lease ? audit.filter((a) => a.type === 'response' && a.lease_id === lease && !a.path.includes('leases/revoke')).map((a) => a.time).sort()[0] : undefined;
  const revoked = lease ? audit.filter((a) => a.type === 'response' && a.path === `sys/leases/revoke/${lease}`).map((a) => a.time).sort().at(-1) : undefined;
  // Approvals in the audit while this run was held: Vault does not log the
  // accessor in clear, so they are linked by time (between held and issued).
  const heldAt = run.at.held;
  const approvedInAudit = heldAt
    ? [...new Set(audit.filter((a) => a.path === 'sys/control-group/authorize' && a.person && a.time >= heldAt && (!issued || a.time <= issued)).map((a) => a.person as string))]
    : []; // each approver once: Vault counts a second yes from the same person once (probe P40)
  // Intercepted: someone else collected the approved handshake. Its unwrap is
  // the successful one in the audit log between the hold and the moment this
  // run noticed (Vault logs no accessor in clear, so by time), with the lease
  // it got. A bare wrapping token has no entity.
  const t = (x: string) => Date.parse(x);
  const other =
    run.status === 'intercepted' && heldAt
      ? audit
          .filter((a) => a.type === 'response' && a.path === 'sys/wrapping/unwrap' && a.lease_id && t(a.time) >= t(heldAt) && (!run.at.intercepted || t(a.time) <= t(run.at.intercepted) + 2000))
          .sort((a, b) => t(a.time) - t(b.time))[0]
      : undefined;
  const sessions = run.username ? pg.filter((p) => p.user === run.username) : [];
  const links: ReceiptLink[] = [
    {
      rule: 'lease id',
      from: 'run file',
      to: 'Vault audit (issued)',
      state: issued ? 'matched' : 'missing',
      evidence: lease,
    },
    {
      rule: 'lease id',
      from: 'run file',
      to: 'Vault audit (revoked)',
      state: revoked ? 'matched' : 'missing',
      evidence: lease,
    },
    {
      rule: 'username',
      from: 'run file',
      to: 'PostgreSQL log (sessions)',
      state: sessions.length ? 'matched' : 'missing',
      evidence: run.username,
    },
    {
      rule: 'application_name',
      from: 'run file',
      to: 'PostgreSQL change_log',
      state: change && change.application_name === `handshake:${run.run}` ? 'matched' : 'missing',
      evidence: `handshake:${run.run}`,
    },
    {
      rule: 'username',
      from: 'PostgreSQL change_log',
      to: 'run file',
      state: change && change.db_user === run.username ? 'matched' : 'missing',
      evidence: change?.db_user,
    },
  ];
  if (run.approvals_needed) {
    const same = [...approvedInAudit].sort().join(',') === [...(run.approvers ?? [])].sort().join(',');
    links.push({
      rule: 'time window (Vault logs no accessor in clear)',
      from: 'run file (Vault request lookup)',
      to: 'Vault audit (authorize)',
      state: same && approvedInAudit.length > 0 ? 'matched' : 'missing',
      evidence: approvedInAudit.join(', ') || undefined,
    });
  }
  if (run.status === 'intercepted') {
    links.push({
      rule: 'time window (Vault logs no accessor in clear)',
      from: 'run file (intercepted)',
      to: 'Vault audit (the other unwrap)',
      state: other ? 'matched' : 'missing',
      evidence: other ? `${other.time}, ${other.person ?? 'no entity: the wrapping token itself'}` : undefined,
    });
  }
  const approvers = run.approvers ?? [];
  return {
    run: run.run,
    headline:
      run.status === 'intercepted'
        ? `someone else collected ${run.requester}'s approved handshake; every lease on ${run.db_role} was revoked`
        : run.tier === 1
        ? `${run.requester}'s identity was enough to change ${run.table}`
        : `${run.requester} changed ${run.table} after ${approvers.join(' and ') || 'nobody'} said yes`,
    status: run.status,
    requested_by: run.requester,
    approved_by: approvers,
    approvals_from_vault: approvedInAudit,
    credential: { username: run.username, role: run.db_role, issued_at: issued, revoked_at: revoked, lived_seconds: secs(issued, revoked) },
    change: change
      ? { table: change.table_name, key: change.row_key, before: change.old_row[column], after: change.new_row[column], by: change.db_user, at: change.at }
      : undefined,
    refusals: run.refusals ?? [],
    interception: other ? { at: other.time, lease_id: other.lease_id!, by: other.person ?? 'no entity: the wrapping token itself' } : undefined,
    links,
  };
}

export function receiptMarkdown(r: Receipt): string {
  const rows = [
    ['Requested by', r.requested_by],
    ['Approved by', r.approved_by.length ? r.approved_by.join(', ') : 'nobody needed: identity alone'],
    ['Credential', `\`${r.credential.username ?? '?'}\` (${r.credential.role})`],
    ['Lived', r.credential.lived_seconds !== undefined ? `${r.credential.lived_seconds} s` : 'not measured'],
    ['Change', r.change ? `${r.change.table} ${r.change.key}: ${String(r.change.before)} to ${String(r.change.after)}, by ${r.change.by}` : 'no change_log row'],
    ['Refused', r.refusals.length ? r.refusals.map((x) => `${x.id} ${x.answer}`).join('; ') : 'none tried'],
    ['Outcome', r.status],
  ];
  return [
    `# Receipt ${r.run}`,
    '',
    r.headline,
    '',
    '| | |',
    '| --- | --- |',
    ...rows.map(([k, v]) => `| ${k} | ${v} |`),
    '',
    '## Links',
    '',
    '| Rule | From | To | State |',
    '| --- | --- | --- | --- |',
    ...r.links.map((l) => `| ${l.rule} | ${l.from} | ${l.to} | ${l.state} |`),
    '',
  ].join('\n');
}
