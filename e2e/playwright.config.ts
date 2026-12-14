// playwright.config.ts: the live stack, a real browser, Keycloak's own pages,
// nothing mocked.
import { defineConfig, devices } from '@playwright/test';
import { labCaSpkiArg, urls } from './helpers/env';

export default defineConfig({
  testDir: './tests',
  globalSetup: './global-setup.ts',
  globalTeardown: './global-teardown.ts',
  fullyParallel: false,
  workers: 1, // the journeys share one Vault, one database and one stage
  timeout: 240_000,
  expect: { timeout: 20_000 },
  reporter: [['list'], ['html', { open: 'never' }]],
  use: {
    ...devices['Desktop Chrome'],
    baseURL: urls.web,
    viewport: { width: 1440, height: 900 },
    trace: 'retain-on-failure',
    storageState: '.auth/sam.json',
    screenshot: 'only-on-failure',
    launchOptions: { args: [labCaSpkiArg()] },
  },
});
