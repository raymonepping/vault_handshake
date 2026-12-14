// global-teardown.ts: leave the stage as the show starts it, and forget the
// stage-hand hand the journeys used (the show's first make tier opens the browser).
import { execFileSync } from 'node:child_process';
import path from 'node:path';
import { make, ROOT } from './helpers/env';

export default async function () {
  make('stage-reset');
  execFileSync(path.join(ROOT, 'scripts/login.sh'), ['--forget', 'sam'], { stdio: 'ignore', timeout: 60_000 });
}
