import { useEffect, useRef, useState } from 'react';
import { request } from './realApi';
import { useWorkspace } from './workspace';

// One timer per dashboard. A minute tick also updates time-based overdue counts.
export function useChangeSignal(local: boolean) {
  const [revision, setRevision] = useState(0);
  useEffect(() => {
    let previous = '';
    let checking = false;
    let lastRefresh = 0;
    const controller = new AbortController();
    async function check() {
      if (checking || document.hidden || !navigator.onLine) return;
      checking = true;
      try {
        const next = local ? String(Date.now()) : await request<string>('/changes', {signal:controller.signal});
        if (controller.signal.aborted || document.hidden) return;
        if (previous !== next || Date.now() - lastRefresh >= 60000) {
          previous = next;
          lastRefresh = Date.now();
          setRevision(n => n + 1);
        }
      } catch {
        previous = '';
      } finally {
        checking = false;
      }
    }
    function resume() {
      previous = '';
      void check();
    }
    const timer = window.setInterval(check, 3000);
    document.addEventListener('visibilitychange', resume);
    window.addEventListener('focus', resume);
    window.addEventListener('online', resume);
    return () => {
      controller.abort();
      window.clearInterval(timer);
      document.removeEventListener('visibilitychange', resume);
      window.removeEventListener('focus', resume);
      window.removeEventListener('online', resume);
    };
  }, [local]);
  return revision;
}

// Defer updates during edits and apply the latest revision when the form closes.
export function useLiveRefresh(refresh: () => Promise<unknown>, paused = false) {
  const { revision } = useWorkspace();
  const seen = useRef(revision);
  const [running, setRunning] = useState(false);
  useEffect(() => {
    if (paused || running || seen.current === revision) return;
    seen.current = revision;
    setRunning(true);
    void refresh().finally(() => setRunning(false));
  }, [revision, paused, running, refresh]);
}
