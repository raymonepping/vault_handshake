// GET /api/status: whether each source answers. Vault health is unauthenticated;
// nothing here carries a secret.
import { live } from '../plugins/collector.ts';

export default defineEventHandler(async () => {
  const health = await fetch(`${cfg.vaultNodes[0]}/v1/sys/health?standbyok=true&perfstandbyok=true`).then((r) => r.status).catch(() => 0);
  const kc = await fetch(`${cfg.issuer}/.well-known/openid-configuration`).then((r) => r.status).catch(() => 0);
  const token = await vault.call(consoleToken(), 'GET', 'auth/token/lookup-self').then((a) => (a.status === 200 ? { ttl: a.body.data.ttl } : { status: a.status })).catch(() => null);
  return { vault: health, keycloak: kc, console_token: token, collector: live.errors, observer: observerUser() ? 'issued' : 'not yet' };
});
