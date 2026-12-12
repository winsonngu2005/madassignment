// Start work immediately and overlap its duration with the visible indicator.
// Background reads and live searches don't use this presentation timing.
export async function withProgress<T>(work: Promise<T>): Promise<T> {
  if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return work;
  const minimum = new Promise<void>(resolve => window.setTimeout(resolve, 1050));
  try {
    return await work;
  } finally {
    await minimum;
  }
}

let toastTimer: number | undefined;
let activeToast: HTMLDivElement | undefined;

export function toast(message: string, kind: 'ok' | 'err' = 'ok') {
  window.clearTimeout(toastTimer);
  activeToast?.remove();
  const el = document.createElement('div');
  activeToast = el;
  el.className = `toast toast--${kind} toast--show`;
  el.setAttribute('role', kind === 'err' ? 'alert' : 'status');
  const icon = document.createElement('i');
  icon.className = `fa-solid fa-circle-${kind === 'ok' ? 'check' : 'exclamation'}`;
  icon.setAttribute('aria-hidden', 'true');
  // An open native dialog sits above the rest of the document.
  const dialog = kind === 'err' && document.querySelector('dialog[open]');
  (dialog || document.body).appendChild(el);
  el.append(icon, document.createTextNode(message));
  const duration = kind === 'err' ? 4600 : 3400;
  el.style.setProperty('--notice-duration', duration + 'ms');
  toastTimer = window.setTimeout(() => {
    el.classList.remove('toast--show');
    toastTimer = window.setTimeout(() => el.remove(), 220);
  }, duration);
}

export function fmtDateTime(v?: string | null): string {
  if (!v) return '—';
  return v;
}

export function dueLabel(ticket: { due_at?: string | null; status: string }): string {
  if (!ticket.due_at) return '—';
  const diff = new Date(ticket.due_at.replace(' ', 'T')).getTime() - Date.now();
  if (diff < 0) return `${ticket.due_at} (Overdue for ${Math.max(1, Math.floor(Math.abs(diff) / 86_400_000))} days)`;
  if (diff <= 86_400_000) return `${ticket.due_at} (Almost Overdue)`;
  return ticket.due_at;
}

export function mapLink(lat?: number | null, lng?: number | null): string {
  if (lat == null || lng == null) return '';
  return `https://www.openstreetmap.org/?mlat=${lat}&mlon=${lng}#map=18/${lat}/${lng}`;
}

export function displayTime(value?: string|null) {
  if (!value) return '—';
  if (!value.endsWith('Z')) return value;
  return new Date(value).toLocaleString('en-GB',{dateStyle:'short',timeStyle:'short'});
}
