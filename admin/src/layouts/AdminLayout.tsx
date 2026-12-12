import { useEffect, useState } from 'react';
import { NavLink, Outlet, useLocation, useNavigate } from 'react-router-dom';
import { api as normalApi } from '../api';
import { sandboxApi } from '../api/mock/mockApi';
import { useAuth } from '../auth';
import type { DutyStatus } from '../models';
import { toast } from '../util';

const SANDBOX_MODE_KEY = 'myhanns_sandbox_mode';

export default function AdminLayout() {
  const { user, logout, isAdmin } = useAuth();
  const navigate = useNavigate();
  const location = useLocation();
  const [sidebarPinned, setSidebarPinned] = useState(false);
  const [sidebarHovered, setSidebarHovered] = useState(false);
  const sidebarExpanded = sidebarPinned || sidebarHovered;
  const isUnassignedRoute = new URLSearchParams(location.search).get('scope') === 'unassigned';
  const [unassigned, setUnassigned] = useState(0);
  const [pendingRequests, setPendingRequests] = useState(0);
  const [dutyStatus, setDutyStatus] = useState<DutyStatus>(user?.duty_status ?? 'on_duty');
  const [sandboxEnabled, setSandboxEnabled] = useState(() => localStorage.getItem(SANDBOX_MODE_KEY) === 'on');
  const sandbox = isAdmin && sandboxEnabled;
  const api = sandbox ? sandboxApi : normalApi;

  useEffect(() => { setDutyStatus(user?.duty_status ?? 'on_duty'); }, [user?.id, user?.duty_status]);

  useEffect(() => {
    if (!sandbox) return;
    document.documentElement.classList.add('sandbox-theme');
    return () => document.documentElement.classList.remove('sandbox-theme');
  }, [sandbox]);

  const toggleDuty = async () => {
    if (sandbox) return;
    if (!user) return;
    const next: DutyStatus = dutyStatus === 'on_duty' ? 'off_duty' : 'on_duty';
    try {
      const updated = await api.updateDutyStatus(user.id, next);
      setDutyStatus(updated.duty_status ?? next);
      toast(next === 'on_duty' ? 'You are now On Duty.' : 'You are now Off Duty.');
    } catch (err) {
      toast(err instanceof Error ? err.message : 'Could not update duty status.', 'err');
    }
  };

  useEffect(() => {
    if (!isAdmin) return;
    let active = true;
    const refreshBadges = () => {
      void api
        .listTickets({ scope: 'unassigned' })
        .then((tickets) => { if (active) setUnassigned(tickets.length); })
        .catch(() => undefined);
      void api
        .listRequests()
        .then((list) => { if (active) setPendingRequests(list.length); })
        .catch(() => undefined);
    };
    refreshBadges();
    const id = window.setInterval(refreshBadges, 2_000);
    return () => {
      active = false;
      window.clearInterval(id);
    };
  }, [api, isAdmin, location.pathname, location.search]);

  const isStaff = user?.role === 'staff';

  const toggleSandbox = (enabled: boolean) => {
    setSandboxEnabled(enabled);
    localStorage.setItem(SANDBOX_MODE_KEY, enabled ? 'on' : 'off');
    if (enabled) navigate('/sandbox');
    else if (location.pathname === '/sandbox') navigate('/tickets', { replace: true });
  };

  return (
    <div className={`shell${sandbox ? ' sandbox-mode' : ''}`}>
      <aside
        className={`sidebar${sidebarExpanded ? '' : ' is-collapsed'}`}
        onPointerEnter={(event) => {
          if (event.pointerType === 'mouse' && window.matchMedia('(min-width: 701px)').matches) {
            setSidebarHovered(true);
          }
        }}
        onPointerLeave={() => setSidebarHovered(false)}
      >
        <div className="sidebar__body">
          <button
            type="button"
            className="sidebar__toggle"
            onClick={() => setSidebarPinned((pinned) => !pinned)}
            aria-label="Keep sidebar open"
            aria-pressed={sidebarPinned}
            title={sidebarPinned ? 'Return sidebar to automatic mode' : 'Keep sidebar open'}
          >
            <i className="fa-solid fa-bars" aria-hidden="true" />
          </button>
          <div className="sidebar__brand">
            <span className="brand-logo-wrap"><img className="brand-logo" src="images/logo.png" alt="" /></span>
            <span className="brand-label">
              MyHanns
              <small>Web Admin Panel</small>
            </span>
          </div>

          <nav className="sidebar__nav">
            {sandbox && (
              <NavLink to="/sandbox" className={({ isActive }) => `sidebar__link${isActive ? ' is-active' : ''}`} title="Sandbox Tickets">
                <i className="fa-solid fa-flask" aria-hidden="true" />
                <span className="label">Sandbox Tickets</span>
              </NavLink>
            )}
            <NavLink to="/statistics" className={({ isActive }) => `sidebar__link${isActive ? ' is-active' : ''}`} title={isAdmin ? 'Dashboard' : 'Statistics'}><i className="fa-solid fa-chart-simple" aria-hidden="true" /><span className="label">{isAdmin ? 'Dashboard' : 'Statistics'}</span></NavLink>
            <NavLink
              to="/tickets"
              className={({ isActive }) => `sidebar__link${isActive && !isUnassignedRoute ? ' is-active' : ''}`}
              title="Ticket Pool"
            >
              <i className="fa-regular fa-rectangle-list" aria-hidden="true" />
              <span className="label">Ticket Pool</span>
            </NavLink>

            {isAdmin && (
              <NavLink
                to="/tickets?scope=unassigned"
                className={({ isActive }) => `sidebar__link${isActive && isUnassignedRoute ? ' is-active' : ''}`}
                aria-label={`Unassigned, ${unassigned} tickets`}
                title="Unassigned tasks"
              >
                <i className="fa-solid fa-user-slash" aria-hidden="true" />
                <span className="label">Unassigned</span>
                <span className="nav-badge" title={`${unassigned} unassigned tickets`}>
                  {unassigned}
                </span>
              </NavLink>
            )}

            <NavLink
              to="/zones"
              className={({ isActive }) => `sidebar__link${isActive ? ' is-active' : ''}`}
              title="Staff Zones"
            >
              <i className="fa-solid fa-location-crosshairs" aria-hidden="true" />
              <span className="label">{isStaff ? 'My Zones' : 'Staff Zones'}</span>
            </NavLink>

            {isAdmin && (
              <>
                <NavLink
                  to="/requests"
                  className={({ isActive }) => `sidebar__link${isActive ? ' is-active' : ''}`}
                  aria-label="Requests"
                  title="Staff requests"
                >
                  <i className="fa-regular fa-bell" aria-hidden="true" />
                  <span className="label">Requests</span>
                  {pendingRequests > 0 && (
                    <span className="nav-badge" title={`${pendingRequests} pending staff requests`}>
                      {pendingRequests}
                    </span>
                  )}
                </NavLink>
              </>
            )}
          </nav>

          <div className="sidebar__foot">
            {/* profile row + sign out row, aligned as two stacked rows */}
            <div className="who">
              <i className="fa-solid fa-circle-user" aria-hidden="true" />
              <span className="who__name">{user?.name}</span>
            </div>
            {isAdmin && <button className="btn btn--sm sidebar-action" aria-label={sandbox ? 'Exit Sandbox' : 'Sandbox Mode'} onClick={() => toggleSandbox(!sandbox)}><i className="fa-solid fa-flask" aria-hidden="true" /><span className="label">{sandbox ? 'Exit Sandbox' : 'Sandbox Mode'}</span></button>}
            <button className={`duty-switch sidebar-action${dutyStatus === 'on_duty' ? ' is-on' : ''}`} disabled={sandbox} onClick={() => void toggleDuty()} title="Change duty availability">
              <i className="fa-solid fa-rotate" aria-hidden="true" />
              <span className="label">{dutyStatus === 'on_duty' ? 'On Duty' : 'Off Duty'}</span>
            </button>
            <button
              className="btn btn--sm sidebar-action"
              onClick={() => {
                if (sandbox) localStorage.removeItem(SANDBOX_MODE_KEY);
                logout();
                navigate('/login');
              }}
              title="Sign out"
            >
              <i className="fa-solid fa-arrow-right-from-bracket" aria-hidden="true" />
              <span className="label">Sign out</span>
            </button>
          </div>
        </div>
      </aside>
      <main className="content">
        {sandbox && (
          <div className="sandbox-banner">
            <strong>Sandbox Mode · isolated local data</strong>
            <button className="btn btn--ghost" onClick={() => toggleSandbox(false)}>Exit Sandbox</button>
          </div>
        )}
        <Outlet key={sandbox ? 'sandbox' : 'normal'} context={{ api, sandbox }} />
      </main>
    </div>
  );
}
