// global-teardown.ts: leave the stage as the show starts it.
import { make } from './helpers/env';

export default async function () {
  make('stage-reset');
}
