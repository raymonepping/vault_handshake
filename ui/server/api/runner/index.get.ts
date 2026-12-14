// GET /api/runner: is the runner there, what did it run last, and may the
// signed-in person ask.
export default defineEventHandler(async (event) => {
  const s = requireSession(event);
  const r = await runnerCall('GET', '/run');
  return { available: r.status === 200, run: r.run, error: r.status === 200 ? undefined : r.error, may_ask: mayAsk(s.person), requester: getStory().requester };
});
