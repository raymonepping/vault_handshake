// server/lib/audit.ts: one Vault audit line in, at most one event out (D19).
// Only the handshake namespace's story paths become events; everything else
// (tool tokens, health, capabilities checks) is ignored. Vault's own words
// (errors) are kept verbatim for the Engineer view.
import type { HsEvent, Lane, Kind } from './events.ts';
import { isHmac } from './redact.ts';

interface AuditAuth {
  display_name?: string;
  entity_id?: string;
  identity_policies?: string[] | null;
  policies?: string[] | null;
}
interface AuditLine {
  type?: string;
  time?: string;
  error?: string | null;
  auth?: AuditAuth | null;
  request?: { id?: string; path?: string; operation?: string; namespace?: { path?: string }; mount_type?: string };
  response?: { data?: Record<string, unknown> | null; secret?: { lease_id?: string } | null; wrap_info?: Record<string, unknown> | null };
}

// "handshake-auth-jwt-carol" -> { door: "jwt", person: "carol" }
export function personOf(displayName?: string): { door: string; person: string } | null {
  const m = /-auth-(oidc|jwt)-([a-z][a-z0-9-]*)$/.exec(displayName ?? '');
  return m ? { door: m[1], person: m[2] } : null;
}

// Vault wraps its errors as "1 error occurred:\n\t* <text>\n\n".
export function vaultSaid(error?: string | null): string {
  if (!error) return '';
  const lines = error.split('\n').map((l) => l.replace(/^\s*\*\s*/, '').trim()).filter(Boolean);
  const body = lines.filter((l) => !/^\d+ errors? occurred:?$/.test(l));
  return (body.length ? body : lines).join('; ');
}

const TIER_OF: Record<string, number> = { 'tier1-flags': 1, 'tier2-fares': 2, 'tier3-payout': 3 };

function ev(line: AuditLine, node: string, lane: Lane, kind: Kind, actor: string, eng: string, exec: string, detail: Record<string, unknown> = {}): HsEvent {
  return {
    id: `audit:${line.request?.id ?? ''}:${line.type}:${node}`,
    at: line.time ?? new Date().toISOString(),
    source: 'vault-audit',
    lane,
    kind,
    actor,
    title_engineer: eng,
    title_executive: exec,
    detail: { node, ...detail },
  };
}

export function parseAuditLine(raw: string, node: string, namespace = 'handshake'): HsEvent | null {
  let line: AuditLine;
  try {
    line = JSON.parse(raw);
  } catch {
    return null;
  }
  if (line.request?.namespace?.path !== `${namespace}/`) return null;
  const path = line.request?.path ?? '';
  const who = personOf(line.auth?.display_name);
  // Only people's actions are the story: the console's own token (its
  // observer credential) and the tool tokens (stage reset) are not.
  if (!who && !/^auth\/(jwt|oidc)\//.test(path)) return null;
  const actor = who?.person ?? 'console';
  const said = vaultSaid(line.error);
  const denied = /permission denied/.test(said);

  // A person's token through Keycloak (jwt/ or oidc/ login): the response.
  if (/^auth\/(jwt|oidc)\/(login|oidc\/callback)$/.test(path) && line.type === 'response' && !line.error) {
    const p = personOf(line.auth?.display_name);
    if (!p) return null;
    const pol = (line.auth?.identity_policies ?? []).join(', ');
    return ev(line, node, 'keycloak', 'human', p.person,
      `auth/${p.door}: Keycloak vouches for ${p.person}; identity policies ${pol || 'none'}`,
      `${p.person} signed in through Keycloak`, { door: p.door, entity: line.auth?.entity_id, policies: line.auth?.identity_policies ?? [] });
  }

  const creds = /^database\/creds\/([a-z0-9-]+)$/.exec(path);
  if (creds) {
    const role = creds[1];
    const tier = TIER_OF[role];
    if (line.type === 'request' && /control group approval/.test(said)) {
      return ev(line, node, 'vault', 'machine', actor, `GET database/creds/${role}: held, Vault answers with a wrapping token (${said.split(',')[0]})`,
        `Vault holds ${actor}'s request until enough people say yes`, { role, tier, held: true });
    }
    if (line.type === 'response' && line.error && denied) {
      return ev(line, node, 'vault', 'refusal', actor, `GET database/creds/${role}: 403 ${said}`,
        `Vault refused: ${actor}'s policy does not name ${role}`, { role, tier, layer: 'vault-policy', said });
    }
    if (line.type === 'response' && !line.error && line.response?.secret?.lease_id) {
      const user = line.response.data?.username;
      return ev(line, node, 'vault', 'machine', actor,
        `GET database/creds/${role}: 200, lease ${line.response.secret.lease_id}${typeof user === 'string' && !isHmac(user) ? `, user ${user}` : ''}`,
        `Vault handed ${actor} a short-lived database user`, { role, tier, lease_id: line.response.secret.lease_id, username: isHmac(user) ? undefined : user });
    }
    return null;
  }

  if (path === 'sys/control-group/authorize' && line.type === 'response') {
    if (line.error) {
      return ev(line, node, 'approvers', 'refusal', actor, `sys/control-group/authorize: ${denied ? '403 ' : ''}${said}`,
        `Vault did not count ${actor}'s yes: ${actor} is not an approver here`, { layer: denied ? 'vault-policy' : 'vault', said });
    }
    const approved = line.response?.data?.approved;
    return ev(line, node, 'approvers', 'human', actor,
      `sys/control-group/authorize as ${actor}: approved=${String(approved)}`,
      approved === true ? `${actor} said yes, and that completes the quorum` : `${actor} said yes; Vault still waits`, { approved });
  }

  if (path === 'sys/wrapping/unwrap' && line.type === 'response') {
    if (line.error) {
      const missing = /further authorization/.test(said);
      return ev(line, node, 'vault', 'refusal', actor, `sys/wrapping/unwrap: ${denied ? '403 ' : ''}${said}`,
        missing ? `Vault refused: not enough people have said yes yet` : denied ? `Vault refused: ${actor} may not collect a handshake` : `Vault refused: that handshake was already used`,
        { layer: missing ? 'missing-approval' : denied ? 'vault-policy' : 'vault-wrapping', said });
    }
    const lease = line.response?.secret?.lease_id;
    if (!lease) return null;
    return ev(line, node, 'vault', 'machine', actor, `sys/wrapping/unwrap: 200, lease ${lease}`,
      `${actor} collected the approved credential`, { lease_id: lease, role: lease.split('/')[2], tier: TIER_OF[lease.split('/')[2] ?? ''] });
  }

  const revoke = /^sys\/leases\/revoke\/(database\/creds\/[a-z0-9-]+\/\S+)$/.exec(path);
  if (revoke && line.type === 'response' && !line.error) {
    return ev(line, node, 'vault', 'done', actor, `PUT sys/leases/revoke/${revoke[1]}: 204`,
      `${actor} gave the credential back; Vault removes the user`, { lease_id: revoke[1] });
  }
  return null;
}
