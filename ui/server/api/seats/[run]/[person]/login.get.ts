// GET /api/seats/:run/:person/login: an approver's seat (D18). Keycloak's own
// login page opens for that person (login_hint, prompt=login); the state is
// bound to the presenter's session that pressed the seat. The console does
// not decide who may approve: Vault does, with the person's own token.
import { pkceChallenge, randomToken } from '../../../../lib/pkce.ts';

export default defineEventHandler((event) => {
  const session = requireSession(event);
  const run = getRouterParam(event, 'run') ?? '';
  const person = getRouterParam(event, 'person') ?? '';
  const r = readRun(run);
  if (!r) throw createError({ statusCode: 404, statusMessage: 'no such run' });
  if (!r.accessor) throw createError({ statusCode: 409, statusMessage: 'this run was never held: identity alone' });
  if (!getStory().people[person]) throw createError({ statusCode: 404, statusMessage: 'no such person' });
  const origin = originOf(event);
  const verifier = randomToken(48);
  const nonce = randomToken(16);
  const state = loginStates.put({ kind: 'seat', verifier, nonce, origin, sid: session.id, run, person });
  log('seat.login_started', { run, person, presenter: session.person });
  return sendRedirect(event, authorizeUrl(state, pkceChallenge(verifier), nonce, origin, { login_hint: person, prompt: 'login' }), 302);
});
