// The three handshakes through the screen. The terminal half runs as make
// tier<n> (stage-hand hand); every approval goes through an approver seat and
// Keycloak's own login page, as a presenter does it.
import { test, expect, type Page } from '@playwright/test';
import { keycloakLogin } from '../helpers/auth';
import { make, startTier, waitForRun } from '../helpers/env';

async function pickTier(page: Page, n: number) {
  await page.goto('/');
  await page.getByRole('button', { name: new RegExp(`^${n} ·`) }).click();
  await expect(page.getByRole('button', { name: new RegExp(`^${n} ·`) })).toHaveAttribute('aria-pressed', 'true');
}

async function approveAt(page: Page, person: string, first: string) {
  await page.getByRole('link', { name: `Sign in as ${first} to approve` }).click();
  await keycloakLogin(page, person);
  await expect(page.getByRole('status').filter({ hasText: 'Seat:' })).toContainText('Vault: 200');
}

test('tier 1, fist bump: identity is enough; PostgreSQL refuses R1 and R2; the receipt joins', async ({ page }) => {
  const since = Date.now();
  await pickTier(page, 1);
  await expect(page.getByText('Identity is enough', { exact: true })).toBeVisible();
  const done = startTier(1);
  await waitForRun(1, 'done', since);
  expect(await done).toBe(0);
  const receipt = page.locator('.receipt');
  await expect(receipt.locator('.headline')).toContainText("sam's identity was enough");
  await expect(receipt.getByText('missing')).toHaveCount(0);
  await expect(page.locator('.swim')).toContainText('database/creds/tier1-flags');
  await expect(page.locator('.swim')).toContainText('pg_roles');
  const refused = page.locator('section', { has: page.getByRole('heading', { name: 'Refused handshakes' }) });
  await expect(refused).toContainText('permission denied for table fares');
  await expect(refused).toContainText('must be owner of table feature_flags');
});

test('tier 2, handshake: held, the wrong person at a seat sends nothing, Alice says yes', async ({ page }) => {
  const since = Date.now();
  await pickTier(page, 2);
  const done = startTier(2);
  await waitForRun(2, 'held', since);
  await expect(page.getByText('not issued')).toBeVisible();
  await expect(page.getByText('0 of 1 approval')).toBeVisible();
  // Bob signs in at Alice's seat: the console refuses before Vault is asked.
  await page.getByRole('link', { name: 'Sign in as Alice to approve' }).click();
  await keycloakLogin(page, 'bob');
  await expect(page.getByRole('status').filter({ hasText: 'Seat:' })).toContainText('nothing was sent to Vault');
  await page.getByRole('button', { name: 'Dismiss' }).click();
  await approveAt(page, 'alice', 'Alice');
  await waitForRun(2, 'done', since);
  expect(await done).toBe(0);
  await pickTier(page, 2);
  await expect(page.locator('.receipt .headline')).toContainText('after alice said yes');
  await expect(page.locator('.receipt').getByText('missing')).toHaveCount(0);
});

test('tier 3, secret handshake: one yes is not enough, two are', async ({ page }) => {
  const since = Date.now();
  await pickTier(page, 3);
  const done = startTier(3);
  await waitForRun(3, 'held', since);
  await approveAt(page, 'alice', 'Alice');
  await expect(page.getByText('1 of 2 approvals')).toBeVisible();
  await expect(page.getByText('not issued')).toBeVisible();
  await approveAt(page, 'bob', 'Bob');
  await waitForRun(3, 'done', since);
  expect(await done).toBe(0);
  await pickTier(page, 3);
  await expect(page.locator('.receipt .headline')).toContainText('after alice and bob said yes');
});

test('refused handshakes: every Vault layer, Carol cannot approve herself', async ({ page }) => {
  make('refusals');
  await page.goto('/');
  const refused = page.locator('section', { has: page.getByRole('heading', { name: 'Refused handshakes' }) });
  for (const id of ['R3', 'R4', 'R5', 'R6a', 'R6b', 'R6c', 'R7']) await expect(refused.getByText(id, { exact: true })).toBeVisible();
  await expect(refused).toContainText('Sentinel rule (EGP)');
  await page.getByRole('button', { name: 'Executive' }).click();
  await expect(refused).toContainText('Carol approved her own request; only other people count.');
  await page.getByRole('button', { name: 'Engineer' }).click();
  await expect(refused).toContainText('Request needs further authorization');
});

test('Engineer and Executive say the same events in two ways', async ({ page }) => {
  await pickTier(page, 2);
  const swim = page.locator('.swim');
  await expect(swim).toContainText('sys/control-group/authorize');
  await page.getByRole('button', { name: 'Executive' }).click();
  await expect(swim).not.toContainText('sys/control-group/authorize');
  await expect(swim).toContainText('said yes');
});

test('the keyboard moves between tiers', async ({ page }) => {
  await pickTier(page, 1);
  await page.locator('body').press('ArrowRight');
  await expect(page.getByRole('button', { name: /^2 ·/ })).toHaveAttribute('aria-pressed', 'true');
  await page.locator('body').press('ArrowLeft');
  await expect(page.getByRole('button', { name: /^1 ·/ })).toHaveAttribute('aria-pressed', 'true');
});
