// POST /api/auth/logout: the session row goes. Keycloak's own session was
// already ended right after sign-in (auth.ts), so there is nothing to end
// there. Approvers' kept tokens stay: their approvals still count until the
// run collects.
export default defineEventHandler((event) => {
  const s = sessions.destroy(getCookie(event, SID));
  deleteCookie(event, SID, { path: '/' });
  log('session.ended', { person: s?.person ?? null });
  return { signed_out: true };
});
