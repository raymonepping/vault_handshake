// GET /api/status: whether each source answers. Vault health is unauthenticated;
// nothing here carries a secret.
import { live } from '../plugins/collector.ts';

// The HTTP status of a GET, 0 when it fails or takes more than 5 s (a hung
// dependency is reported, not waited on).
async function statusOf(url: string): Promise<number> {
  const ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), 5000);
  try {
    return (await fetch(url, { signal: ctl.signal })).status;
  } catch {
    return 0;
  } finally {
    clearTimeout(timer);
  }
}

export default defineEventHandler(async () => {
  const health = await statusOf(`${cfg.vaultNodes[0]}/v1/sys/health?standbyok=true&perfstandbyok=true`);
  const kc = await statusOf(`${cfg.issuer}/.well-known/openid-configuration`);
  const token = await vault.call(consoleToken(), 'GET', 'auth/token/lookup-self').then((a) => (a.status === 200 ? { ttl: a.body.data.ttl } : { status: a.status })).catch(() => null);
  return { vault: health, keycloak: kc, console_token: token, collector: live.errors, observer: observerUser() ? 'issued' : 'not yet' };
});
