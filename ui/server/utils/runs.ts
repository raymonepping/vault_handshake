// server/utils/runs.ts: the run files Ansible writes (.build/runs, mounted
// read-only): hs-<run>.json per tier run, rf-<time>.json per refusals run.
// Non-secret by construction (D15); validated before use.
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join } from 'node:path';
import type { RunFile } from '../lib/receipt.ts';

export const RUN_ID = /^hs-\d{14}-[0-9a-f]{4}$/;

export interface RefusalsFile {
  kind: 'refusals';
  at: string;
  refusals: { id: string; layer: string; who: string; status: number; answer: string }[];
}

export function listRunFiles(): { name: string; mtime: number }[] {
  try {
    return readdirSync(cfg.runsDir)
      .filter((n) => /^(hs-\d{14}-[0-9a-f]{4}|rf-\d{14})\.json$/.test(n))
      .map((n) => ({ name: n, mtime: statSync(join(cfg.runsDir, n)).mtimeMs }))
      .sort((a, b) => a.name.localeCompare(b.name));
  } catch {
    return [];
  }
}

export function readRun(id: string): RunFile | null {
  if (!RUN_ID.test(id)) return null;
  try {
    const r = JSON.parse(readFileSync(join(cfg.runsDir, `${id}.json`), 'utf8'));
    return r.run === id ? (r as RunFile) : null;
  } catch {
    return null;
  }
}

export function readRefusals(name: string): RefusalsFile | null {
  try {
    const r = JSON.parse(readFileSync(join(cfg.runsDir, name), 'utf8'));
    return r.kind === 'refusals' ? (r as RefusalsFile) : null;
  } catch {
    return null;
  }
}
