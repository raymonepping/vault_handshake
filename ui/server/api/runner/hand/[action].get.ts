// GET /api/runner/hand/<action>: the requester's hand ran out, so the Ask
// button sends the browser here. Keycloak's own login page opens for the
// requester (login_hint, prompt=login), bound to this console session; the
// callback logs them in to Vault's jwt/ door with their own token, gives that
// token to the runner as their hand, starts <action> and returns to the
// console. The CLI's browser login (which ends on a localhost:8250 page) is
// not used from the console.
import { pkceChallenge, randomToken } from '../../../lib/pkce.ts';

export default defineEventHandler((event) => {
  const session = requireSession(event);
  const action = getRouterParam(event, 'action') as RunnerAction;
  if (!RUNNER_ACTIONS.includes(action)) throw createError({ statusCode: 404, statusMessage: 'no such run' });
  if (!mayAsk(session.person)) throw createError({ statusCode: 403, statusMessage: `only ${getStory().requester} asks: the run uses their hand` });
  const origin = originOf(event);
  const verifier = randomToken(48);
  const nonce = randomToken(16);
  const person = getStory().requester;
  const state = loginStates.put({ kind: 'hand', verifier, nonce, origin, sid: session.id, person, action });
  log('hand.login_started', { person, action });
  return sendRedirect(event, authorizeUrl(state, pkceChallenge(verifier), nonce, origin, { login_hint: person, prompt: 'login' }), 302);
});
