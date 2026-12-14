// The Ask buttons: the console asks the runner on the Mac to start make
// tier<n> with the requester's own hand. Sam's stage-hand hand is made first,
// so the runner's make reuses it instead of opening a browser.
import { test, expect } from '@playwright/test';
import { signIn } from '../helpers/auth';
import { make, waitForRun } from '../helpers/env';

test('Ask as Sam runs make tier1 on the Mac; the run lands on the screen', async ({ page }) => {
  make('login');
  const since = Date.now();
  await page.goto('/');
  await page.getByRole('button', { name: /^1 ·/ }).click();
  await page.getByRole('button', { name: /^Ask as Sam/ }).click();
  await waitForRun(1, 'done', since);
  await expect(page.getByRole('status').filter({ hasText: 'make tier1 finished' })).toBeVisible();
  await expect(page.locator('.receipt .headline')).toContainText("sam's identity was enough");
});

test('only the requester asks: an approver sees why the button is off', async ({ browser }) => {
  const page = await browser.newPage({ storageState: { cookies: [], origins: [] } });
  await signIn(page, 'alice');
  const ask = page.getByRole('button', { name: /^Ask as Sam/ });
  await expect(ask).toBeDisabled();
  await expect(page.getByText('Only sam asks: the run uses their own hand.').first()).toBeVisible();
  // The console refuses the write too, not only the button.
  const status = await page.evaluate(async () => (await fetch('/api/runner/tier1', { method: 'POST' })).status);
  expect(status).toBe(403);
  await page.close();
});
