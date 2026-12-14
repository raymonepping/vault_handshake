// POST /api/runner/<tier1|tier2|tier3|refusals>: the requester, signed in to
// the console, asks the runner on the Mac to start that make target with
// their own hand. When the runner says the hand will not last (428), the
// answer is { sign_in }: the browser goes through Keycloak for the requester
// in the same tab and comes back to the console (api/runner/hand).
export default defineEventHandler(async (event) => {
  const s = requireSession(event);
  const action = getRouterParam(event, 'action') as RunnerAction;
  if (!RUNNER_ACTIONS.includes(action)) throw createError({ statusCode: 404, statusMessage: 'no such run' });
  if (!mayAsk(s.person)) throw createError({ statusCode: 403, statusMessage: `only ${getStory().requester} asks: the run uses their hand` });
  const r = await runnerCall('POST', `/run/${action}`);
  log('runner.start', { person: s.person, action, status: r.status });
  if (r.status === 428) return { sign_in: `/api/runner/hand/${action}` };
  if (r.status === 409) throw createError({ statusCode: 409, statusMessage: `a run is going: make ${r.run?.action ?? ''}`.trim() });
  if (r.status !== 202) throw createError({ statusCode: 503, statusMessage: r.error ?? 'the runner refused' });
  setResponseStatus(event, 202);
  return { run: r.run };
});
