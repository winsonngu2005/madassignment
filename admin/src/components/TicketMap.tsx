import { useLayoutEffect, useRef, useState } from 'react';
import { mapLink } from '../util';

export default function TicketMap({ location, lat, lng }: { location: string; lat?: number | null; lng?: number | null }) {
  const [showMap, setShowMap] = useState(false);
  const actions = useRef<HTMLDivElement>(null);
  const hasMap = lat != null && lng != null && Number.isFinite(lat) && Number.isFinite(lng) &&
    Math.abs(lat) <= 90 && Math.abs(lng) <= 180;

  useLayoutEffect(() => {
    const row = actions.current;
    const wrapper = row?.parentElement;
    if (!row || !wrapper) return;

    const items = Array.from(row.children) as HTMLElement[];
    const positions = () => items.map(item => ({ x: item.offsetLeft, y: item.offsetTop }));
    const motion = { duration: 320, easing: 'ease-in-out' };
    const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
    const movements: (Animation | undefined)[] = [];
    let heightAnimation: Animation | undefined;
    let previous = positions();
    let previousHeight = row.offsetHeight;

    const observer = new ResizeObserver(() => {
      const next = positions();
      const nextHeight = row.offsetHeight;
      if (!reducedMotion.matches) {
        if (previousHeight !== nextHeight) {
          const from = heightAnimation?.playState === 'running'
            ? wrapper.getBoundingClientRect().height : previousHeight;
          heightAnimation?.cancel();
          heightAnimation = wrapper.animate({ height: [`${from}px`, `${nextHeight}px`] }, motion);
        }
        const bounds = row.getBoundingClientRect();
        items.forEach((item, index) => {
          const { x, y } = next[index];
          const old = previous[index];
          if (old.y === y) return;
          const visual = item.getBoundingClientRect();
          const startX = Math.max(0, Math.min(old.x + visual.left - bounds.left - x, row.clientWidth - item.offsetWidth));
          const startY = old.y + visual.top - bounds.top - y;
          movements[index]?.cancel();
          movements[index] = item.animate({
            transform: [`translate(${startX - x}px, ${startY - y}px)`, 'translate(0, 0)'],
          }, motion);
        });
      }
      previous = next;
      previousHeight = nextHeight;
    });
    observer.observe(row);
    items.forEach(item => observer.observe(item));
    return () => {
      observer.disconnect();
      heightAnimation?.cancel();
      movements.forEach(animation => animation?.cancel());
    };
  }, [hasMap]);

  if (!hasMap) return <>{location}</>;

  const bounds = [Math.max(-180, lng - 0.003), Math.max(-90, lat - 0.002),
    Math.min(180, lng + 0.003), Math.min(90, lat + 0.002)];
  const query = new URLSearchParams({
    bbox: bounds.join(','),
    layer: 'mapnik',
    marker: [lat, lng].join(','),
  });

  return (
    <div className="ticket-map">
      <div>
        <div className="ticket-map__actions" ref={actions}>
          <span>{location}</span>
          <button type="button" className="btn btn--ghost btn--sm" aria-expanded={showMap}
            onClick={() => setShowMap(visible => !visible)}>
            <span>{showMap ? 'Hide map' : 'Show map'}</span>
            <i className="fa-solid fa-angle-down disclosure-arrow" aria-hidden="true" />
          </button>
          <a href={mapLink(lat, lng)} target="_blank" rel="noopener noreferrer">Open in OpenStreetMap</a>
        </div>
      </div>
      {showMap && <iframe
        title="Location marked by the resident"
        src={`https://www.openstreetmap.org/export/embed.html?${query}`}
        referrerPolicy="no-referrer"
      />}
    </div>
  );
}
