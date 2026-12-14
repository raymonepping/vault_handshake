// GET /api/events: server-sent events. First the recent ring (marked
// history), then every new event as it happens, and a 'beat' event every
// 15 s to keep proxies from closing the stream (h3 1.x has no comment push;
// the page listens for history and live only). Every event passes redact() on its
// way out.
import { redact } from '../lib/redact.ts';

export default defineEventHandler(async (event) => {
  requireSession(event);
  const stream = createEventStream(event);
  // Push only once send() is reading the stream: an awaited push before it
  // waits forever (found in prompt 07).
  const live: string[] = [];
  let ready = false;
  const off = hub.subscribe((e) => {
    const data = JSON.stringify(redact(e));
    if (ready) stream.push({ event: 'live', data }).catch(() => {});
    else live.push(data);
  });
  setTimeout(async () => {
    for (const e of hub.recent()) await stream.push({ event: 'history', data: JSON.stringify(redact(e)) }).catch(() => {});
    for (const data of live) await stream.push({ event: 'live', data }).catch(() => {});
    ready = true;
  }, 0);
  const beat = setInterval(() => stream.push({ event: 'beat', data: '' }).catch(() => {}), 15_000);
  stream.onClosed(() => {
    off();
    clearInterval(beat);
  });
  return stream.send();
});
