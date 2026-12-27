import { useCallback, useLayoutEffect, useRef, type ReactNode } from 'react';

export default function SlidingTabs({
  label,
  className,
  children,
}: {
  label: string;
  className: string;
  children: ReactNode;
}) {
  const row = useRef<HTMLElement>(null);
  const indicator = useRef<HTMLSpanElement>(null);
  const previous = useRef<HTMLButtonElement | null>(null);
  const movement = useRef<Animation>();

  const alignIndicator = useCallback((animate = false) => {
    const track = row.current;
    const active = track?.querySelector<HTMLButtonElement>('button[aria-pressed="true"]') ?? null;
    const marker = indicator.current;
    if (!marker || !track) return;
    const changed = previous.current !== null && active !== previous.current;
    previous.current = active;
    marker.hidden = !active;
    if (!active) {
      movement.current?.cancel();
      return;
    }
    const { offsetLeft: x, offsetTop: y, offsetWidth: width, offsetHeight: height } = active;
    const destination = `translate3d(${x}px, ${y}px, 0)`;
    if (marker.style.width === `${width}px` && marker.style.height === `${height}px` &&
        Number(marker.dataset.x) === x && Number(marker.dataset.y) === y) return;
    const start = marker.getBoundingClientRect();
    const bounds = track.getBoundingClientRect();
    movement.current?.cancel();
    marker.style.width = `${width}px`;
    marker.style.height = `${height}px`;
    marker.style.transform = destination;
    marker.dataset.x = String(x);
    marker.dataset.y = String(y);
    if (!animate || !changed || !start.width || !width ||
        window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;

    const fromX = start.left - bounds.left - track.clientLeft + track.scrollLeft;
    const fromY = start.top - bounds.top - track.clientTop + track.scrollTop;
    const distance = x - fromX;
    movement.current = marker.animate([
      { transform: `translate3d(${fromX}px, ${fromY}px, 0) scaleX(${start.width / width})` },
      { transform: `translate3d(${fromX + distance * .52}px, ${fromY + (y - fromY) * .52}px, 0) scale(1.14, .94)`, offset: .42 },
      { transform: `translate3d(${x + Math.sign(distance) * 2}px, ${y}px, 0) scaleX(.99)`, offset: .8 },
      { transform: destination },
    ], { duration: 320, easing: 'cubic-bezier(.22,.65,.32,1)' });
  }, []);

  useLayoutEffect(() => alignIndicator(true));
  useLayoutEffect(() => {
    if (!row.current) return;
    const observer = new ResizeObserver(() => alignIndicator());
    observer.observe(row.current);
    row.current.querySelectorAll('button').forEach(button => observer.observe(button));
    return () => {
      observer.disconnect();
      movement.current?.cancel();
    };
  }, [alignIndicator]);

  return (
    <nav ref={row} className={`sliding-tabs ${className}`} aria-label={label}>
      <span className="sliding-tabs__indicator" aria-hidden="true" ref={indicator} />
      {children}
    </nav>
  );
}
