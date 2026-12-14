// server/lib/vault.ts: a small Vault client for the console. Every call names
// its token explicitly (the console's own, or an approver's kept token);
// nothing is ambient. Timeouts use a referenced timer: AbortSignal.timeout
// once let a fetch hang for 19 minutes (measured in an earlier lab).

export interface VaultAnswer<T = any> {
  status: number;
  body: T | null;
  said: string; // Vault's first error, verbatim, or ''
}

export interface VaultClient {
  call<T = any>(token: string, method: string, path: string, body?: unknown): Promise<VaultAnswer<T>>;
}

export function vaultClient(addrs: string[], namespace: string, timeoutMs = 8000): VaultClient {
  let current = 0;
  return {
    async call(token, method, path, body) {
      let lastErr: unknown;
      for (let i = 0; i < addrs.length; i++) {
        const addr = addrs[(current + i) % addrs.length];
        const ctl = new AbortController();
        const timer = setTimeout(() => ctl.abort(), timeoutMs);
        try {
          const res = await fetch(`${addr}/v1/${path}`, {
            method,
            headers: {
              'X-Vault-Token': token,
              'X-Vault-Namespace': namespace,
              ...(body === undefined ? {} : { 'Content-Type': 'application/json' }),
            },
            body: body === undefined ? undefined : JSON.stringify(body),
            signal: ctl.signal,
          });
          current = (current + i) % addrs.length;
          const text = await res.text();
          let json: any = null;
          try {
            json = text ? JSON.parse(text) : null;
          } catch {
            json = null;
          }
          const said = (json?.errors?.[0] ?? '').replace(/\s+/g, ' ').trim();
          return { status: res.status, body: json, said };
        } catch (e) {
          lastErr = e; // a node that does not answer: try the next one
        } finally {
          clearTimeout(timer);
        }
      }
      throw new Error(`vault: no node answered (${String((lastErr as Error)?.message ?? lastErr)})`);
    },
  };
}
