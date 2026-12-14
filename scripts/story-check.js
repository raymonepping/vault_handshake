#!/usr/bin/env node
// scripts/story-check.js: validate config/story.json (the people, the three
// tiers, the refusals) and print a digest. Standard library only. Exit 1 on
// any error.
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';

const LAYERS = new Set(['vault-policy', 'missing-approval', 'egp', 'vault-wrapping', 'postgres-grant']);
const APPROVER_GROUPS = ['change-approvers', 'crown-keepers'];

export function check(doc) {
  const errors = [];
  const err = (m) => errors.push(m);
  const tables = new Set(doc.tables ?? []);
  const groups = new Set(Object.keys(doc.groups ?? {}));
  const people = doc.people ?? {};
  if (tables.size !== 8) err(`tables: expected eight, got ${tables.size}`);
  for (const [user, p] of Object.entries(people)) {
    if (!/^[a-z][a-z0-9-]{1,31}$/.test(user)) err(`person ${user}: not a user name`);
    for (const g of p.groups ?? []) if (!groups.has(g)) err(`person ${user}: unknown group ${g}`);
  }
  const used = new Set(Object.values(people).flatMap((p) => p.groups ?? []));
  for (const g of groups) if (!used.has(g)) err(`group ${g}: nobody is in it`);
  const req = people[doc.requester];
  if (!req) err(`requester ${doc.requester}: not a person`);
  else {
    if (!req.groups.includes('engineers')) err(`requester ${doc.requester}: must be an engineer`);
    for (const g of APPROVER_GROUPS) if (req.groups.includes(g)) err(`requester ${doc.requester}: must not be in ${g} (the self-approval test stays clean)`);
  }
  const carol = people.carol;
  if (!carol || !['engineers', ...APPROVER_GROUPS].every((g) => carol.groups.includes(g))) {
    err('carol: must be an engineer and in both approver groups (refusal R5)');
  }
  const tierIds = new Set();
  for (const t of doc.tiers ?? []) {
    const at = `tier ${t.tier}`;
    if (tierIds.has(t.tier)) err(`${at}: duplicate`);
    tierIds.add(t.tier);
    if (!tables.has(t.table) || t.table === 'change_log') err(`${at}: table ${t.table} is not a changeable table`);
    if (!/^tier[123]-[a-z]+$/.test(t.db_role ?? '')) err(`${at}: db_role ${t.db_role} must be tierN-<name>`);
    if (t.before === t.after) err(`${at}: before and after are the same`);
    if (t.mechanism === 'identity') {
      if (t.approver_group !== null || t.approvals !== 0) err(`${at}: identity alone takes no approvers`);
    } else if (t.mechanism === 'control-group') {
      if (!APPROVER_GROUPS.includes(t.approver_group)) err(`${at}: unknown approver group ${t.approver_group}`);
      const members = Object.values(people).filter((p) => p.groups.includes(t.approver_group)).length;
      if (!(t.approvals >= 1 && t.approvals < members)) err(`${at}: ${t.approvals} of ${members} is not a quorum that leaves a choice`);
    } else err(`${at}: unknown mechanism ${t.mechanism}`);
  }
  if ([1, 2, 3].some((n) => !tierIds.has(n)) || tierIds.size !== 3) err('tiers: expected exactly 1, 2 and 3');
  const rIds = new Set();
  for (const r of doc.refusals ?? []) {
    if (rIds.has(r.id) || !/^R[0-9]+$/.test(r.id)) err(`refusal ${r.id}: id must be unique Rn`);
    rIds.add(r.id);
    if (!LAYERS.has(r.layer)) err(`refusal ${r.id}: unknown layer ${r.layer}`);
    if (!people[r.as]) err(`refusal ${r.id}: unknown person ${r.as}`);
    if (r.tier !== null && !tierIds.has(r.tier)) err(`refusal ${r.id}: unknown tier ${r.tier}`);
  }
  return errors;
}

export function digest(doc) {
  return createHash('sha256').update(JSON.stringify(doc)).digest('hex').slice(0, 12);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const doc = JSON.parse(readFileSync(new URL('../config/story.json', import.meta.url)));
  const errors = check(doc);
  if (errors.length) {
    for (const e of errors) console.error(`story-check: ${e}`);
    process.exit(1);
  }
  const tiers = doc.tiers.map((t) => `${t.tier} ${t.name} (${t.approvals ? `${t.approvals} of ${t.approver_group}` : 'identity'})`).join(', ');
  console.log(`story-check: ok, ${Object.keys(doc.people).length} people, tiers ${tiers}, ${doc.refusals.length} refusals, digest ${digest(doc)}`);
}
