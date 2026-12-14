import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, writeFileSync, appendFileSync, mkdtempSync, rmSync, renameSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { parseAuditLine, personOf, vaultSaid } from '../server/lib/audit.ts';
import { parsePgLine, runOf } from '../server/lib/pglog.ts';
import { redact } from '../server/lib/redact.ts';
import { Hub } from '../server/lib/events.ts';
import { Tail } from '../server/lib/tail.ts';

const audit = readFileSync(new URL('./fixtures/audit.jsonl', import.meta.url), 'utf8').trim().split('\n');
const pg = readFileSync(new URL('./fixtures/pg.jsonl', import.meta.url), 'utf8').trim().split('\n');
const byPath = (p: string, pred: (l: any) => boolean = () => true) => audit.find((l) => JSON.parse(l).request.path === p && pred(JSON.parse(l)))!;

test('a person is read from the display name', () => {
  assert.deepEqual(personOf('handshake-auth-jwt-carol'), { door: 'jwt', person: 'carol' });
  assert.deepEqual(personOf('handshake-auth-oidc-sam'), { door: 'oidc', person: 'sam' });
  assert.equal(personOf('token-ansible-platform'), null);
});

test("Vault's error wrapper is removed, its words kept", () => {
  assert.equal(vaultSaid('1 error occurred:\n\t* permission denied\n\n'), 'permission denied');
});

test('a jwt/ login is a human event on the Keycloak lane', () => {
  const e = parseAuditLine(byPath('auth/jwt/login'), 'vault-1')!;
  assert.equal(e.lane, 'keycloak');
  assert.equal(e.kind, 'human');
  assert.match(e.title_engineer, /Keycloak vouches for/);
});

test('a held read is a machine event on the Vault lane', () => {
  const e = parseAuditLine(byPath('database/creds/tier2-fares'), 'vault-2')!;
  assert.equal(e.lane, 'vault');
  assert.equal(e.detail?.held, true);
});

test('an approval is a human event on the Approvers lane, a refused one a refusal', () => {
  const ok = parseAuditLine(byPath('sys/control-group/authorize', (l) => !l.error), 'vault-1')!;
  assert.equal(ok.lane, 'approvers');
  assert.equal(ok.kind, 'human');
  const no = parseAuditLine(byPath('sys/control-group/authorize', (l) => !!l.error), 'vault-1')!;
  assert.equal(no.kind, 'refusal');
  assert.match(no.title_engineer, /permission denied/);
});

test('an early unwrap names the missing approval', () => {
  const e = parseAuditLine(byPath('sys/wrapping/unwrap', (l) => !!l.error), 'vault-1')!;
  assert.equal(e.kind, 'refusal');
  assert.equal(e.detail?.layer, 'missing-approval');
});

test('a direct tier 1 credential shows its lease and clear username; a revoke is done', () => {
  const e = parseAuditLine(byPath('database/creds/tier1-flags'), 'vault-1')!;
  assert.match(String(e.detail?.lease_id), /^database\/creds\/tier1-flags\//);
  assert.match(String(e.detail?.username), /^v-handshak-tier1-/);
  const r = parseAuditLine(audit.find((l) => JSON.parse(l).request.path.startsWith('sys/leases/revoke/'))!, 'vault-1')!;
  assert.equal(r.kind, 'done');
});

test('a policy refusal on a credential path is a refusal naming the layer', () => {
  const e = parseAuditLine(byPath('database/creds/observer'), 'vault-1')!;
  assert.equal(e.kind, 'refusal');
  assert.equal(e.detail?.layer, 'vault-policy');
});

test("a non-person token's credential is not a story event (the console's observer)", () => {
  const line = JSON.parse(byPath('database/creds/tier1-flags'));
  line.auth.display_name = 'token-hs-console';
  assert.equal(parseAuditLine(JSON.stringify(line), 'vault-1'), null);
});

test('tool and housekeeping paths are not story events', () => {
  assert.equal(parseAuditLine(byPath('sys/capabilities-self'), 'vault-1'), null);
  assert.equal(parseAuditLine('not json', 'vault-1'), null);
});

test('PostgreSQL: sessions, refusals, and only the story users', () => {
  const events = pg.map((l) => parsePgLine(l));
  assert.equal(events[0]?.kind, 'machine');
  assert.equal(events[1]?.kind, 'done');
  assert.equal(events[1]?.run, 'hs-20261214133318-77c7');
  assert.equal(events[2]?.kind, 'refusal');
  assert.equal(events[2]?.detail?.layer, 'postgres-grant');
  assert.equal(events[3], null);
  assert.equal(events[0]?.at.endsWith('Z'), true);
  assert.equal(runOf('handshake:hs-20261214133318-77c7:R1'), 'hs-20261214133318-77c7');
});

test('no event built from the fixtures carries a token, an HMAC or a password', () => {
  const all = [...audit.map((l) => parseAuditLine(l, 'vault-1')), ...pg.map((l) => parsePgLine(l))].filter(Boolean);
  const text = JSON.stringify(all);
  assert.doesNotMatch(text, /hv[sbr]\./);
  assert.doesNotMatch(text, /hmac-sha256:/);
  assert.doesNotMatch(text, /"password"/);
});

test('redact drops secret keys and token shapes at any depth', () => {
  const out = redact({
    a: { token: 'x', password: 'y', keep: 'hvs.' + 'A'.repeat(24) + ' and more' },
    list: [{ client_token: 'z', note: 'eyJabcdefghij.eyJabcdefghij.abcdefghijkl' }],
  });
  assert.deepEqual(out, { a: { keep: '[redacted] and more' }, list: [{ note: '[redacted]' }] });
});

test('the hub keeps a ring, drops duplicates and fans out', () => {
  const hub = new Hub(2);
  const got: string[] = [];
  hub.subscribe((e) => got.push(e.id));
  const mk = (id: string) => ({ id, at: '', source: 'console' as const, lane: 'vault' as const, kind: 'machine' as const, actor: '', title_engineer: '', title_executive: '' });
  assert.equal(hub.publish(mk('a')), true);
  assert.equal(hub.publish(mk('a')), false);
  hub.publish(mk('b'));
  hub.publish(mk('c'));
  assert.deepEqual(hub.recent().map((e) => e.id), ['b', 'c']);
  assert.deepEqual(got, ['a', 'b', 'c']);
});

test('the tailer starts at the end, reads new lines, survives truncation and replacement', () => {
  const dir = mkdtempSync(join(tmpdir(), 'tail-'));
  const f = join(dir, 'log');
  writeFileSync(f, 'old\n');
  const t = new Tail(f);
  assert.deepEqual(t.read(), []);
  appendFileSync(f, 'one\ntw');
  assert.deepEqual(t.read(), ['one']);
  appendFileSync(f, 'o\n');
  assert.deepEqual(t.read(), ['two']);
  writeFileSync(f, 'new\n');
  assert.deepEqual(t.read(), ['new']);
  writeFileSync(join(dir, 'next'), 'fresh\n');
  renameSync(join(dir, 'next'), f);
  assert.deepEqual(t.read(), ['fresh']);
  rmSync(dir, { recursive: true });
});
