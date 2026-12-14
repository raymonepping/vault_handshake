// GET /api/layers: which tool owns what (make layers writes it).
import { readFileSync } from 'node:fs';

export default defineEventHandler(() => {
  try {
    return JSON.parse(readFileSync(cfg.layersFile, 'utf8'));
  } catch {
    throw createError({ statusCode: 404, statusMessage: 'no layers yet: run make layers' });
  }
});
