// GET /api/auth/callback: Keycloak returns here, for the presenter, for an
// approver's seat, and for the requester's hand (an Ask button). The state is
// single use. A seat's callback must come from the browser session that
// pressed the seat, for the person on that seat;
// then that person logs in to Vault's jwt/ door with their own token and says
// yes with it. Their Vault token stays server side until the run collects or
// the request expires (an approval dies with its token, D18).
export default defineEventHandler(async (event) => {
  const q = getQuery(event);
  const st = loginStates.take(String(q.state ?? ''));
  if (!st) throw createError({ statusCode: 400, statusMessage: 'unknown or used sign-in state; start again' });
  if (q.error) throw createError({ statusCode: 401, statusMessage: `Keycloak: ${String(q.error)}` });
  const tokens = await exchangeCode(String(q.code ?? ''), st.verifier, st.origin);
  const who = claimsOf(tokens, st.nonce);
  // Keycloak has vouched; its session is not needed any more (see auth.ts).
  await endKeycloakSession(tokens.refresh_token);

  if (st.kind === 'presenter') {
    const s = sessions.create({ person: who.person, name: who.name, groups: who.groups });
    setSessionCookie(event, s.id);
    log('session.created', { person: who.person });
    return sendRedirect(event, '/', 302);
  }

  // The requester's hand for an Ask button: their own token, through jwt/,
  // handed to the runner on the Mac, which writes it and starts the run.
  if (st.kind === 'hand') {
    const presenter = currentSession(event);
    if (!presenter || presenter.id !== st.sid) throw createError({ statusCode: 403, statusMessage: 'this sign-in was started from another session' });
    const home = (said: string) => sendRedirect(event, `/?ask=${encodeURIComponent(st.action ?? '')}&said=${encodeURIComponent(said)}`, 302);
    if (who.person !== st.person) {
      log('hand.wrong_person', { want: st.person, signed_in: who.person });
      return home(`signed in as ${who.person}, not ${st.person}: nothing was started`);
    }
    const login = await vault.call('', 'POST', 'auth/jwt/login', { role: 'person', jwt: tokens.access_token });
    if (login.status !== 200) {
      log('hand.vault_login_refused', { person: who.person, status: login.status });
      return home(`Vault: ${login.status} ${login.said}`);
    }
    const token: string = login.body.auth.client_token;
    const r = await runnerCall('POST', `/run/${st.action}`, { hand: token });
    log('hand.run_started', { person: who.person, action: st.action, status: r.status });
    if (r.status === 202) return home(`${who.person} signed in; make ${st.action} is running on the Mac`);
    // The runner did not take it: sign that token out again.
    await vault.call(token, 'POST', 'auth/token/revoke-self').catch(() => null);
    return home(`the runner did not start make ${st.action}: ${r.error ?? r.status}`);
  }

  // An approver's seat.
  const presenter = currentSession(event);
  if (!presenter || presenter.id !== st.sid) throw createError({ statusCode: 403, statusMessage: 'this seat was opened from another session' });
  const back = (said: string) => sendRedirect(event, `/?run=${encodeURIComponent(st.run ?? '')}&seat=${encodeURIComponent(st.person ?? '')}&said=${encodeURIComponent(said)}`, 302);
  if (who.person !== st.person) {
    log('seat.wrong_person', { run: st.run, seat: st.person, signed_in: who.person });
    return back(`signed in as ${who.person}, not ${st.person}: nothing was sent to Vault`);
  }
  const run = readRun(st.run ?? '');
  if (!run?.accessor) return back('the run is gone');
  // A token already kept for this seat says yes again (Vault counts it once);
  // a second Vault login would leave the first token behind, unrevoked.
  const kept = keptApprovals.get(run.run)?.get(who.person);
  let token: string;
  if (kept && (await vault.call(kept.token, 'GET', 'auth/token/lookup-self').catch(() => null))?.status === 200) {
    token = kept.token;
  } else {
    const login = await vault.call('', 'POST', 'auth/jwt/login', { role: 'person', jwt: tokens.access_token });
    if (login.status !== 200) {
      log('seat.vault_login_refused', { run: run.run, person: who.person, status: login.status });
      return back(`Vault: ${login.status} ${login.said}`);
    }
    token = login.body.auth.client_token;
  }
  const a = await vault.call(token, 'POST', 'sys/control-group/authorize', { accessor: run.accessor });
  log('seat.authorize', { run: run.run, person: who.person, status: a.status, approved: a.body?.data?.approved ?? null });
  if (a.status === 200) {
    const until = Date.parse(run.at.held ?? run.at.requested) + cfg.quorumTtl * 1000;
    if (!keptApprovals.has(run.run)) keptApprovals.set(run.run, new Map());
    keptApprovals.get(run.run)!.set(who.person, { token, until });
    return back(`Vault: 200, approved=${String(a.body?.data?.approved)}`);
  }
  // Nothing to keep: sign that token out at once (a kept one stays kept).
  if (!kept || kept.token !== token) {
    const r = await vault.call(token, 'POST', 'auth/token/revoke-self').catch((e: Error) => ({ status: 0, said: e.message }));
    if (r.status !== 204) log('seat.revoke_failed', { run: run.run, person: who.person, status: r.status });
  }
  return back(`Vault: ${a.status} ${a.said}`);
});
