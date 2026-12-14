// GET /api/healthz: the process answers. No Vault data, no session needed.
export default defineEventHandler(() => ({ ok: true }));
