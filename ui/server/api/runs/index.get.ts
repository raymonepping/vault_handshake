// GET /api/runs: every run on the stage (since the last stage reset), newest last.
export default defineEventHandler(() => {
  return listRunFiles()
    .filter((f) => f.name.startsWith('hs-'))
    .map((f) => readRun(f.name.replace(/\.json$/, '')))
    .filter(Boolean)
    .map((r) => ({ run: r!.run, tier: r!.tier, name: r!.name, requester: r!.requester, status: r!.status, approvers: r!.approvers ?? [], at: r!.at }));
});
