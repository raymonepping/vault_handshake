// make screenshots: docs/screenshots, desktop and phone, with a held tier 3
// on screen (one approval in), then the receipt of a finished run.
import { test, expect } from '@playwright/test';
import path from 'node:path';
import { keycloakLogin } from '../helpers/auth';
import { ROOT, startTier, waitForRun } from '../helpers/env';

const shot = (name: string) => path.join(ROOT, 'docs/screenshots', `${name}.png`);

test('screenshots @shots', async ({ page }) => {
  const since = Date.now();
  const done = startTier(3);
  await waitForRun(3, 'held', since);
  await page.goto('/');
  await page.getByRole('button', { name: /^3 ·/ }).click();
  await page.getByRole('link', { name: 'Sign in as Alice to approve' }).click();
  await keycloakLogin(page, 'alice');
  await page.getByRole('button', { name: 'Dismiss' }).click();
  await page.getByRole('button', { name: /^3 ·/ }).click();
  await expect(page.getByText('1 of 2 approvals')).toBeVisible();
  await page.waitForTimeout(2500);
  await page.screenshot({ path: shot('main-held-desktop'), fullPage: true });
  await page.setViewportSize({ width: 390, height: 844 });
  // Let the rail's width transition and the swimlane's scroll settle.
  await page.waitForTimeout(1200);
  await page.screenshot({ path: shot('main-held-phone'), fullPage: true });
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.getByRole('link', { name: 'Sign in as Bob to approve' }).click();
  await keycloakLogin(page, 'bob');
  await waitForRun(3, 'done', since);
  expect(await done).toBe(0);
  await page.goto('/');
  await page.getByRole('button', { name: /^3 ·/ }).click();
  await expect(page.locator('.receipt .headline')).toBeVisible();
  await page.waitForTimeout(2500);
  await page.screenshot({ path: shot('main-done-desktop'), fullPage: true });
  await page.getByRole('button', { name: 'Executive' }).click();
  await page.screenshot({ path: shot('main-done-executive'), fullPage: true });
  await page.goto('/runs');
  await page.screenshot({ path: shot('runs-desktop'), fullPage: true });
});
