// The Stats page (ported from vault_identity): what happened (run files,
// refusals, the event stream) and how Vault is doing (sys/metrics on every
// node), each chart with a table view.
import { test, expect, type Page } from '@playwright/test';
import { make, waitForRun, startTier } from '../helpers/env';

const card = (page: Page, id: string) => page.locator('section').filter({ has: page.locator(`#${id}`) }).first();

test('stats: a tier run is counted, with the credential lifetime behind the chart', async ({ page }) => {
  const since = Date.now();
  expect(await startTier(1)).toBe(0);
  await waitForRun(1, 'done', since);
  await page.goto('/stats');
  await expect(card(page, 'st-tiers')).toContainText('1 · Fist bump');
  const life = card(page, 'st-life');
  await expect(life.locator('.viz-hbars li').first()).toBeVisible();
  await life.getByText('Show the numbers').click();
  await expect(life.locator('table tbody tr').first()).toBeVisible();
  make('stage-reset');
});

test('stats: Vault telemetry from every node, with the numbers behind the chart', async ({ page }) => {
  await page.goto('/stats');
  await expect(page.getByRole('heading', { name: 'How Vault is doing', exact: true })).toBeVisible();
  for (const n of ['vault-1', 'vault-2', 'vault-3', 'vault-s']) await expect(card(page, 'st-nodes')).toContainText(n);
  const req = card(page, 'st-requests');
  await expect(req.locator('svg')).toBeVisible({ timeout: 30_000 });
  await req.getByText('Show the numbers').click();
  await expect(req.locator('table th', { hasText: 'vault-s (seal)' })).toBeVisible();
});

test('stats: a chart answers keyboard focus with a tooltip', async ({ page }) => {
  await page.goto('/stats');
  const svg = card(page, 'st-requests').locator('svg');
  await expect(svg).toBeVisible({ timeout: 30_000 });
  await svg.focus();
  await expect(card(page, 'st-requests').locator('.viz-tip')).toBeVisible();
});
