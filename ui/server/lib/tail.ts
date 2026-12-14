// server/lib/tail.ts: read what a log file gained since the last call. A
// cursor per file; a file that shrank or was replaced (another inode) is read
// from its start again. Starts at the current end (D19: from now), so an old
// log is not replayed as if it were live.
import { openSync, readSync, closeSync, statSync } from 'node:fs';

export class Tail {
  private offset = -1;
  private ino = -1;
  private rest = '';
  readonly path: string;

  constructor(path: string) {
    this.path = path;
  }

  // New complete lines since the last call ([] if the file is missing).
  read(maxBytes = 4 * 1024 * 1024): string[] {
    let st;
    try {
      st = statSync(this.path);
    } catch {
      return [];
    }
    if (this.offset < 0) {
      this.offset = st.size;
      this.ino = st.ino;
      return [];
    }
    if (st.ino !== this.ino || st.size < this.offset) {
      this.offset = 0;
      this.ino = st.ino;
      this.rest = '';
    }
    if (st.size === this.offset) return [];
    const len = Math.min(st.size - this.offset, maxBytes);
    const buf = Buffer.alloc(len);
    const fd = openSync(this.path, 'r');
    try {
      readSync(fd, buf, 0, len, this.offset);
    } finally {
      closeSync(fd);
    }
    this.offset += len;
    const text = this.rest + buf.toString('utf8');
    const lines = text.split('\n');
    this.rest = lines.pop() ?? '';
    return lines.filter((l) => l.length > 0);
  }
}
