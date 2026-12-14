// GET /api/runs/:id/receipt: the receipt as JSON (D15).
export default defineEventHandler((event) => receiptOf(getRouterParam(event, 'id') ?? ''));
