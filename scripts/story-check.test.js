import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { check } from './story-check.js';

const doc = () => JSON.parse(readFileSync(new URL('../config/story.json', import.meta.url)));

test('the shipped story is valid', () => {
  assert.deepEqual(check(doc()), []);
});

test('a requester in an approver group is refused', () => {
  const d = doc();
  d.people.sam.groups.push('crown-keepers');
  assert.match(check(d).join(), /must not be in crown-keepers/);
});

test('a quorum that needs every member is refused', () => {
  const d = doc();
  d.tiers[2].approvals = 3;
  assert.match(check(d).join(), /not a quorum/);
});

test('a tier cannot change the change log', () => {
  const d = doc();
  d.tiers[0].table = 'change_log';
  assert.match(check(d).join(), /not a changeable table/);
});

test('an unknown refusal layer is refused', () => {
  const d = doc();
  d.refusals[0].layer = 'vibes';
  assert.match(check(d).join(), /unknown layer/);
});

test('carol must stay the self-approval case', () => {
  const d = doc();
  d.people.carol.groups = ['change-approvers'];
  assert.match(check(d).join(), /carol/);
});
