// server/utils/console.ts: the console's configuration and its long-lived
// singletons (sessions, login states, the event hub, the Vault client, the
// approvers' kept tokens). Read from the environment the compose file sets;
// secrets from mounted files, read when needed, never logged.
import { readFileSync, statSync } from 'node:fs';
import { Hub } from '../lib/events.ts';
import { Sessions } from '../lib/sessions.ts';
import { StateStore } from '../lib/pkce.ts';
import { vaultClient } from '../lib/vault.ts';

const env = (k: string, d = ''): string => process.env[k] ?? d;

export const cfg = {
  namespace: env('VHS_NAMESPACE', 'handshake'),
  vaultNodes: env('VAULT_NODES', 'https://vault-1:8200').split(','),
  issuer: env('KEYCLOAK_ISSUER'), // the same string inside and outside (D12)
  clientId: env('KEYCLOAK_CLIENT_ID', 'handshake-console'),
  clientSecretFile: env('KEYCLOAK_CLIENT_SECRET_FILE', '/run/secrets/console-client-secret'),
  consoleTokenFile: env('CONSOLE_TOKEN_FILE', '/run/secrets/console-token'),
  origins: env('CONSOLE_ORIGINS').split(',').filter(Boolean), // allowlist, first is the default
  auditLogs: env('AUDIT_LOGS').split(',').filter(Boolean).map((p) => { const [node, path] = p.split('='); return { node, path }; }),
  pgLog: env('PG_LOG', '/pglog/postgresql.json'),
  pgHost: env('PG_HOST', 'postgres'),
  caFile: env('NODE_EXTRA_CA_CERTS', '/etc/vhs/ca-chain.pem'),
  runsDir: env('RUNS_DIR', '/runs'),
  layersFile: env('LAYERS_FILE', '/build/layers.json'),
  storyFile: env('STORY_FILE', '/app/config/story.json'),
  quorumTtl: Number(env('VHS_QUORUM_TTL', '600')),
  sessionIdle: Number(env('SESSION_IDLE_SECONDS', '14400')),
  sessionMax: Number(env('SESSION_MAX_SECONDS', '43200')),
  runnerUrl: env('RUNNER_URL'), // the console's hand on the Mac (scripts/runner.js)
  runnerTokenFile: env('RUNNER_TOKEN_FILE', '/run/vhs-runner/runner.token'),
};

// A secret file, re-read when it changes on disk (Ansible writes in place).
const fileCache = new Map<string, { mtime: number; value: string }>();
export function secretFile(path: string): string {
  const st = statSync(path);
  const hit = fileCache.get(path);
  if (hit && hit.mtime === st.mtimeMs) return hit.value;
  const value = readFileSync(path, 'utf8').trim();
  fileCache.set(path, { mtime: st.mtimeMs, value });
  return value;
}
export const consoleToken = () => secretFile(cfg.consoleTokenFile);

export interface Story {
  company: string;
  people: Record<string, { name: string; groups: string[]; role: string }>;
  groups: Record<string, string>;
  requester: string;
  tables: string[];
  tiers: { tier: number; id: string; name: string; approver_group: string | null; approvals: number; db_role: string; table: string; column: string; key: { column: string; value: string }; before: unknown; after: unknown; says: string }[];
  refusals: { id: string; layer: string; as: string; tier: number | null; what: string }[];
}
let story: Story | null = null;
export const getStory = (): Story => (story ??= JSON.parse(readFileSync(cfg.storyFile, 'utf8')));

// Singletons survive Nitro's module reloads in dev through globalThis.
const g = globalThis as unknown as { __hs?: { hub: Hub; sessions: Sessions; states: StateStore; vault: ReturnType<typeof vaultClient>; kept: Map<string, Map<string, { token: string; until: number }>> } };
g.__hs ??= {
  hub: new Hub(800),
  sessions: new Sessions(cfg.sessionIdle * 1000, cfg.sessionMax * 1000),
  states: new StateStore(),
  vault: vaultClient(cfg.vaultNodes, cfg.namespace),
  kept: new Map(),
};
export const hub = g.__hs.hub;
export const sessions = g.__hs.sessions;
export const loginStates = g.__hs.states;
export const vault = g.__hs.vault;
// run id -> person -> an approver's Vault token, kept until the run collects
// or the request expires: revoking it would delete the approval (D18).
export const keptApprovals = g.__hs.kept;

export function log(event: string, fields: Record<string, unknown> = {}) {
  // Structured, one line, never a token (callers pass names and statuses).
  console.log(JSON.stringify({ at: new Date().toISOString(), event, ...fields }));
}
