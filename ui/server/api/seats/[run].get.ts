// GET /api/seats/:run: the quorum seats, as Vault sees them right now
// (sys/control-group/request with the console's token, D14). Tier 1 has no
// seats: identity is enough. The seats are the members of the tier's group
// from the story; who has approved is Vault's answer, never inferred.
export default defineEventHandler(async (event) => {
  const run = readRun(getRouterParam(event, 'run') ?? '');
  if (!run) throw createError({ statusCode: 404, statusMessage: 'no such run' });
  const story = getStory();
  const tier = story.tiers.find((t) => t.tier === run.tier)!;
  if (!run.accessor || !tier.approver_group) {
    return { run: run.run, tier: run.tier, identity: true, group: 'engineers', requester: run.requester, status: run.status };
  }
  const members = Object.entries(story.people).filter(([, p]) => p.groups.includes(tier.approver_group!)).map(([k, p]) => ({ person: k, name: p.name }));
  let vaultSays: { status: number; approved: boolean | null; authorizations: string[]; said: string } = { status: 0, approved: null, authorizations: [], said: '' };
  if (!['done', 'failed', 'intercepted'].includes(run.status)) {
    const a = await vault.call(consoleToken(), 'POST', 'sys/control-group/request', { accessor: run.accessor });
    vaultSays = {
      status: a.status,
      approved: a.body?.data?.approved ?? null,
      authorizations: (a.body?.data?.authorizations ?? []).map((x: { entity_name: string }) => x.entity_name),
      said: a.said,
    };
  } else {
    vaultSays = { status: 200, approved: true, authorizations: run.approvers ?? [], said: 'from the run file: the run is over' };
  }
  const held = Date.parse(run.at.held ?? run.at.requested);
  return {
    run: run.run,
    tier: run.tier,
    identity: false,
    group: tier.approver_group,
    needed: tier.approvals,
    requester: run.requester,
    status: run.status,
    held_at: run.at.held,
    expires_at: new Date(held + cfg.quorumTtl * 1000).toISOString(),
    vault: vaultSays,
    seats: members.map((m) => ({
      ...m,
      approved: vaultSays.authorizations.includes(m.person),
      is_requester: m.person === run.requester,
      kept: keptApprovals.get(run.run)?.has(m.person) ?? false,
    })),
  };
});
