// GET /api/me: who is watching (no token).
export default defineEventHandler((event) => {
  const s = requireSession(event);
  return { person: s.person, name: s.name, groups: s.groups };
});
