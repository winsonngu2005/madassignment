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

function successBadge() {
  const namespace = 'http://www.w3.org/2000/svg';
  const svg = document.createElementNS(namespace, 'svg');
  svg.setAttribute('viewBox', '0 0 24 24');
  svg.setAttribute('class', 'toast-mark');
  svg.setAttribute('focusable', 'false');
  const ring = document.createElementNS(namespace, 'circle');
  ring.setAttribute('cx', '12');
  ring.setAttribute('cy', '12');
  ring.setAttribute('r', '9.5');
  ring.setAttribute('pathLength', '1');
  const check = document.createElementNS(namespace, 'path');
  check.setAttribute('d', 'M7.6 12l2.9 2.9 5.9-6');
  check.setAttribute('pathLength', '1');
  svg.append(ring, check);
  return svg;
}

export function toast(message: string, kind: 'ok' | 'err' = 'ok') {
  window.clearTimeout(toastTimer);
  activeToast?.remove();
  const el = document.createElement('div');
  activeToast = el;
  el.className = `toast toast--${kind} toast--show`;
  el.setAttribute('role', kind === 'err' ? 'alert' : 'status');
  const icon = kind === 'ok' ? successBadge() : document.createElement('i');
  if (icon instanceof HTMLElement) icon.className = 'fa-solid fa-circle-exclamation';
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

export function mapLink(lat?: number | null, lng?: number | null): string {
  if (lat == null || lng == null) return '';
  return `https://www.openstreetmap.org/?mlat=${lat}&mlon=${lng}#map=18/${lat}/${lng}`;
}

export function displayTime(value?: string | null) {
  if (!value) return '—';
  const date = new Date(value.replace(' ', 'T'));
  if (Number.isNaN(date.getTime())) return value;
  return date.toLocaleString('en-GB', { dateStyle: 'short', timeStyle: 'medium' });
}

export function extensionDeadlineFloor(currentDue?: string | null) {
  const deadline = currentDue ? Date.parse(currentDue.replace(' ', 'T')) : 0;
  return Math.max(Date.now(), Number.isFinite(deadline) ? deadline : 0);
}

export function isLaterExtension(proposed?: string | null, currentDue?: string | null) {
  return !!proposed && Date.parse(proposed.replace(' ', 'T')) > extensionDeadlineFloor(currentDue);
}
