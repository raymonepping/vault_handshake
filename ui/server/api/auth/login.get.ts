// GET /api/auth/login: the presenter signs in through Keycloak's own page
// (Authorization Code + PKCE). Any cast member may watch the console; what
// they may do is Vault's decision, not the console's.
import { pkceChallenge, randomToken } from '../../lib/pkce.ts';

export default defineEventHandler((event) => {
  const origin = originOf(event);
  const verifier = randomToken(48);
  const nonce = randomToken(16);
  const state = loginStates.put({ kind: 'presenter', verifier, nonce, origin });
  return sendRedirect(event, authorizeUrl(state, pkceChallenge(verifier), nonce, origin), 302);
});
