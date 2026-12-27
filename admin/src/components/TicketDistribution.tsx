import { useEffect, useRef, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { circleMarker, featureGroup, map, tileLayer } from 'leaflet';
import type { TicketLocation } from '../models';
import Dropdown from './Dropdown';
import 'leaflet/dist/leaflet.css';

function DistributionMap({ points }: { points: TicketLocation[] }) {
  const container = useRef<HTMLDivElement>(null);
  const navigate = useNavigate();
  const locations = JSON.stringify(points);

  useEffect(() => {
    if (!container.current) return;
    const locationsOnMap = JSON.parse(locations) as TicketLocation[];
    const instance = map(container.current, { scrollWheelZoom: false, maxZoom: 19 });
    tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
      attribution: '© <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>',
    }).addTo(instance);
    const markers = featureGroup(locationsOnMap.map(({ id, ticket_no, lat, lng }) => {
      const label = document.createElement('span');
      label.textContent = ticket_no;
      return circleMarker([lat, lng], { radius: 7, color: '#234be0', fillOpacity: 0.8 })
        .bindTooltip(label)
        .on('click', () => navigate('/tickets/' + id));
    })).addTo(instance);
    instance.fitBounds(markers.getBounds(), {
      maxZoom: 16, padding: [28, 28],
    });
    return () => { instance.remove(); };
  }, [locations, navigate]);

  return <div ref={container} aria-label="Ticket locations" style={{ height: 360, borderRadius: 12 }} />;
}

export default function TicketDistribution({ points }: { points: TicketLocation[] }) {
  const [visible, setVisible] = useState(false);
  const navigate = useNavigate();
  return (
    <div className="card chart-card">
      <div className="ticket-distribution__heading">
        <h2>Ticket distribution</h2>
        <span className="badge badge--accepted">{points.length} {points.length === 1 ? 'ticket' : 'tickets'}</span>
      </div>
      {points.length === 0 ? <p>No tickets have a map pin.</p> : <>
        <button type="button" className="btn btn--ghost" aria-expanded={visible} onClick={() => setVisible(value => !value)}>
          <span>{visible ? 'Hide Map' : 'Show Map'}</span>
          <i className="fa-solid fa-angle-down disclosure-arrow" aria-hidden="true" />
        </button>
        {visible && <div className="ticket-distribution__content">
          <DistributionMap points={points} />
          <div className="field">
            <span className="lbl">Open a mapped ticket</span>
            <Dropdown
              ariaLabel="Open a mapped ticket"
              placeholder="Select a ticket"
              value={undefined}
              options={points.map(({ id, ticket_no }) => ({ value: id, label: ticket_no }))}
              onChange={id => navigate('/tickets/' + id)}
            />
          </div>
        </div>}
      </>}
    </div>
  );
}
