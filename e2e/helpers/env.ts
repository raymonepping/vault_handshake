// helpers/env.ts: where things are, the lab's TLS trust, people's passwords
// (read from their files, never logged), and the terminal side of the story
// (make tier1..3 with the stage-hand, as a presenter would type it).
import fs from 'node:fs';
import path from 'node:path';
import https from 'node:https';
import crypto from 'node:crypto';
import { spawn, execFileSync } from 'node:child_process';

export const ROOT = path.resolve(__dirname, '../..');

function readEnvFile(file: string): Record<string, string> {
  const out: Record<string, string> = {};
  if (!fs.existsSync(file)) return out;
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    const m = /^([A-Z0-9_]+)=(.*)$/.exec(line);
    if (m && m[1] !== 'VAULT_LICENSE') out[m[1]] = m[2];
  }
  return out;
}
const merged = { ...readEnvFile(path.join(ROOT, 'config/defaults.conf')), ...readEnvFile(path.join(ROOT, '.env')) };
export const conf = (name: string): string => {
  const v = merged[name];
  if (v === undefined) throw new Error(`configuration value ${name} is not set`);
  return v;
};
export const urls = { web: `https://localhost:${conf('VHS_PORT_WEB')}` };

const LAB_CA = path.join(ROOT, 'vault-tls/ca-chain.pem');
const LEAF = path.join(ROOT, 'vault-tls/vault.crt');
const spki = (pem: string) => crypto.createHash('sha256').update(crypto.createPublicKey(pem).export({ type: 'spki', format: 'der' })).digest('base64');
/** Chromium trusts exactly the lab leaf's and CA's keys (console and Keycloak share the leaf), never ignoreHTTPSErrors. */
export const labCaSpkiArg = () => `--ignore-certificate-errors-spki-list=${spki(fs.readFileSync(LEAF, 'utf8'))},${spki(fs.readFileSync(LAB_CA, 'utf8'))}`;

export const personPassword = (user: string) => fs.readFileSync(path.join(ROOT, '.secrets/identity/users', user), 'utf8').trim();

export interface Run { run: string; tier: number; status: string; approvers?: string[]; accessor?: string }
export function runs(): Run[] {
  const dir = path.join(ROOT, '.build/runs');
  if (!fs.existsSync(dir)) return [];
  return fs.readdirSync(dir).filter((n) => /^hs-.*\.json$/.test(n)).sort().map((n) => JSON.parse(fs.readFileSync(path.join(dir, n), 'utf8')));
}

/** make tier<n> with the stage-hand hand, in the background: the terminal half of the story. */
export function startTier(n: number, as = 'sam'): Promise<number> {
  return new Promise((resolve) => {
    const p = spawn('make', [`tier${n}`, `AS=${as}`], { cwd: ROOT, env: { ...process.env, HANDS: 'stagehand' }, stdio: 'ignore' });
    p.on('exit', (code) => resolve(code ?? 1));
  });
}

export async function waitForRun(tier: number, status: string, since: number, timeoutMs = 120_000): Promise<Run> {
  const end = Date.now() + timeoutMs;
  while (Date.now() < end) {
    const r = runs().filter((x) => x.tier === tier && Date.parse((x as any).at.requested) >= since - 1000).at(-1);
    if (r && r.status === status) return r;
    await new Promise((res) => setTimeout(res, 500));
  }
  throw new Error(`tier ${tier} did not reach ${status}`);
}

export function make(...args: string[]) {
  execFileSync('make', args, { cwd: ROOT, env: { ...process.env, HANDS: 'stagehand', CONFIRM: 'yes' }, stdio: 'ignore', timeout: 300_000 });
}

/** A request to the console with TLS verified against the lab CA only. */
export function served(p: string, opts: { method?: string; headers?: Record<string, string> } = {}): Promise<{ status: number; headers: Record<string, string | string[] | undefined> }> {
  return new Promise((resolve, reject) => {
    const r = https.request(
      { method: opts.method ?? 'GET', host: 'localhost', port: Number(conf('VHS_PORT_WEB')), path: p, ca: [fs.readFileSync(LAB_CA)], headers: opts.headers },
      (res) => {
        res.resume();
        resolve({ status: res.statusCode || 0, headers: res.headers });
      },
    );
    r.on('error', reject);
    r.end();
  });
}
