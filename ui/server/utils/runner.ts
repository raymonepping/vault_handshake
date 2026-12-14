// server/utils/runner.ts: the console's line to the runner on the Mac
// (scripts/runner.js), which starts make tier1..3 or refusals. Bearer token
// from the mounted file, read per call (a runner restart writes a new one).
// Output lines pass redactString before they reach a browser.
import { redactString } from '../lib/redact.ts';

export const RUNNER_ACTIONS = ['tier1', 'tier2', 'tier3', 'refusals'] as const;
export type RunnerAction = (typeof RUNNER_ACTIONS)[number];
export interface RunnerRun { id: number; action: RunnerAction; state: string; started_at: string; duration_ms: number; exit_code: number | null; lines: string[] }

// body: only { hand } (the requester's fresh Vault token), never logged.
export async function runnerCall(method: 'GET' | 'POST', path: string, body?: { hand: string }): Promise<{ status: number; run: RunnerRun | null; error?: string }> {
  if (!cfg.runnerUrl) return { status: 503, run: null, error: 'no runner configured' };
  const ac = new AbortController();
  // A referenced timer, not AbortSignal.timeout: that one can fail to fire.
  const timer = setTimeout(() => ac.abort(), 4000);
  try {
    const headers: Record<string, string> = { authorization: `Bearer ${secretFile(cfg.runnerTokenFile)}` };
    if (body) headers['content-type'] = 'application/json';
    const r = await fetch(`${cfg.runnerUrl}${path}`, { method, headers, body: body ? JSON.stringify(body) : undefined, signal: ac.signal });
    const answer = (await r.json()) as { run?: RunnerRun | null; error?: string };
    const run = answer.run ? { ...answer.run, lines: answer.run.lines.map(redactString) } : null;
    return { status: r.status, run, error: answer.error };
  } catch (e) {
    return { status: 503, run: null, error: `the runner does not answer (make runner-start): ${(e as Error).name}` };
  } finally {
    clearTimeout(timer);
  }
}

// Only the story's requester asks: the run uses their hand, so the person
// pressing the button must be them.
export const mayAsk = (person: string) => person === getStory().requester;
