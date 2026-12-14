// helpers/auth.ts: Keycloak's own login page, as a person types it.
import { expect, type Page } from '@playwright/test';
import { personPassword } from './env';

/** On Keycloak's page: fill in (or keep the hinted) username and the password. */
export async function keycloakLogin(page: Page, user: string) {
  await expect(page.locator('#kc-form-login')).toBeVisible();
  const username = page.locator('#username');
  if (await username.isVisible()) await username.fill(user);
  await page.locator('#password').fill(personPassword(user));
  await page.locator('#kc-login').click();
}

export async function signIn(page: Page, user = 'sam') {
  await page.goto('/');
  await page.getByRole('link', { name: 'Sign in with Keycloak' }).click();
  await keycloakLogin(page, user);
  await expect(page.locator('.persona')).toBeVisible();
}
