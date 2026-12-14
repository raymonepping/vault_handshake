// GET /api/runs/:id/receipt.md: the receipt as Markdown, as a download.
import { receiptMarkdown } from '../../../lib/receipt.ts';

export default defineEventHandler(async (event) => {
  const id = getRouterParam(event, 'id') ?? '';
  const r = await receiptOf(id);
  setHeader(event, 'Content-Type', 'text/markdown; charset=utf-8');
  setHeader(event, 'Content-Disposition', `attachment; filename="receipt-${id}.md"`);
  return receiptMarkdown(r);
});
