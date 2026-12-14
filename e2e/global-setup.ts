// global-setup.ts: the stack must answer; a fresh stage; then sign in once as
// sam through Keycloak's own page and keep that session for every journey.
import { chromium } from '@playwright/test';
import fs from 'node:fs';
import { labCaSpkiArg, make, served, urls } from './helpers/env';
import { signIn } from './helpers/auth';

export default async function () {
  const h = await served('/api/healthz').catch(() => ({ status: 0 }));
  if (h.status !== 200) throw new Error('the console does not answer: make up');
  make('stage-reset');
  fs.mkdirSync('.auth', { recursive: true });
  const browser = await chromium.launch({ args: [labCaSpkiArg()] });
  const page = await browser.newPage({ baseURL: urls.web });
  await signIn(page, 'sam');
  await page.context().storageState({ path: '.auth/sam.json' });
  await browser.close();
}
