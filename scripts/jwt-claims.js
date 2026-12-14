#!/usr/bin/env node
// scripts/jwt-claims.js: read a JWT on stdin, print only its non-secret
// claims (who, groups, audience, issuer, expiry). Never prints the token or
// its signature. Usage: <token producer> | node scripts/jwt-claims.js
import { readFileSync } from 'node:fs';

export function claims(jwt) {
  const parts = String(jwt).trim().split('.');
  if (parts.length !== 3) throw new Error('not a JWT');
  const c = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8'));
  return {
    preferred_username: c.preferred_username,
    groups: c.groups ?? [],
    aud: c.aud,
    azp: c.azp,
    iss: c.iss,
    expires_in_s: c.exp ? c.exp - Math.floor(Date.now() / 1000) : null,
  };
}

if (import.meta.url === `file://${process.argv[1]}`) {
  try {
    console.log(JSON.stringify(claims(readFileSync(0, 'utf8'))));
  } catch (e) {
    console.error(`jwt-claims: ${e.message}`);
    process.exit(1);
  }
}
