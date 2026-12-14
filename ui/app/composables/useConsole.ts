// The screen's data, all from the console's server: who is watching, the
// event stream (SSE), the state snapshot and the seats (polled). Nothing here
// makes an event up; the screen only draws what these return.
export interface HsEvent {
  id: string;
  at: string;
  source: string;
  lane: 'person' | 'keycloak' | 'vault' | 'approvers' | 'postgres';
  kind: 'human' | 'machine' | 'refusal' | 'done';
  actor: string;
  title_engineer: string;
  title_executive: string;
  detail?: Record<string, unknown>;
  run?: string;
  history?: boolean;
}

// Tier and wording survive a reload and the round trip through Keycloak.
function remembered<T>(key: string, fallback: T) {
  const s = useState<T>(key, () => {
    if (!import.meta.client) return fallback;
    const v = localStorage.getItem(key);
    return v === null ? fallback : (JSON.parse(v) as T);
  });
  if (import.meta.client) watch(s, (v) => localStorage.setItem(key, JSON.stringify(v)));
  return s;
}
export const useView = () => remembered<'eng' | 'exec'>('hs-view', 'eng');
export const useTier = () => remembered<number>('hs-tier', 2);

export function useMe() {
  return useState<{ person: string; name: string; groups: string[] } | null | undefined>('hs-me', () => undefined);
}

export async function loadMe() {
  const me = useMe();
  try {
    me.value = await $fetch('/api/me');
  } catch {
    me.value = null;
  }
  return me.value;
}

const MAX = 600;
export function useEvents() {
  const events = useState<HsEvent[]>('hs-events', () => []);
  const connected = useState<boolean>('hs-connected', () => false);
  return { events, connected };
}

let source: EventSource | null = null;
export function connectEvents() {
  if (!import.meta.client || source) return;
  const { events, connected } = useEvents();
  source = new EventSource('/api/events');
  const add = (history: boolean) => (m: MessageEvent) => {
    const e = JSON.parse(m.data) as HsEvent;
    if (events.value.some((x) => x.id === e.id)) return;
    events.value = [...events.value, { ...e, history }].sort((a, b) => a.at.localeCompare(b.at)).slice(-MAX);
  };
  source.addEventListener('history', add(true));
  source.addEventListener('live', add(false));
  source.onopen = () => (connected.value = true);
  source.onerror = () => (connected.value = false);
}

export function usePoll<T>(url: () => string | null, everyMs = 2000) {
  const data = ref<T | null>(null);
  const error = ref<string>('');
  let timer: ReturnType<typeof setInterval> | null = null;
  const tick = async () => {
    const u = url();
    if (!u) {
      data.value = null;
      return;
    }
    try {
      data.value = await $fetch<T>(u);
      error.value = '';
    } catch (e: any) {
      error.value = e?.statusMessage || e?.message || 'unavailable';
    }
  };
  onMounted(() => {
    tick();
    timer = setInterval(tick, everyMs);
  });
  onBeforeUnmount(() => timer && clearInterval(timer));
  watch(url, tick);
  return { data, error, refresh: tick };
}


// The runner on the Mac (scripts/runner.js), through the console: one poll,
// shared by the page's Ask buttons. ask() starts make <action> as the
// requester; the console refuses anyone else.
export interface RunnerRun { id: number; action: string; state: string; started_at: string; duration_ms: number; exit_code: number | null; lines: string[] }
export interface RunnerState { available: boolean; run: RunnerRun | null; error?: string; may_ask: boolean; requester: string }
export function useRunner() {
  const { data: runner, refresh } = usePoll<RunnerState>(() => '/api/runner', 2000);
  // A refused press, kept with its action, until the runner starts a new run.
  const error = ref<{ action: string; message: string } | null>(null);
  const asking = ref(false);
  watch(() => runner.value?.run?.id, () => (error.value = null));
  const busy = computed(() => asking.value || runner.value?.run?.state === 'running');
  async function ask(action: string) {
    asking.value = true;
    error.value = null;
    try {
      const r = await $fetch<{ sign_in?: string }>(`/api/runner/${action}`, { method: 'POST' });
      // The requester's hand ran out: Keycloak in this tab, then back here.
      if (r?.sign_in) return window.location.assign(r.sign_in);
      await refresh();
    } catch (e: any) {
      error.value = { action, message: e?.data?.statusMessage || e?.statusMessage || 'the runner did not start it' };
    } finally {
      asking.value = false;
    }
  }
  return { runner, ask, busy, error };
}
