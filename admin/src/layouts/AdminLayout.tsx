import { useEffect, useState } from 'react';
import { NavLink, Outlet, useLocation, useNavigate } from 'react-router-dom';
import { api as normalApi, USE_MOCK } from '../api';
import { sandboxApi } from '../api/mock/mockApi';
import { useAuth } from '../auth';
import type { DutyStatus } from '../models';
import { needsAssignment } from '../queue';
import { toast, withProgress } from '../util';

const SANDBOX_MODE_KEY = 'myhanns_sandbox_mode';

export default function AdminLayout() {
  const { user, logout, isAdmin } = useAuth();
  const navigate = useNavigate();
  const location = useLocation();
  const isUnassignedRoute = new URLSearchParams(location.search).get('scope') === 'unassigned';
  const [menuOpen, setMenuOpen] = useState(false);
  useEffect(() => {
    setMenuOpen(false);
    window.scrollTo(0, 0);
  }, [location.pathname, isUnassignedRoute]);
  const [unassigned, setUnassigned] = useState(0);
  const [pendingRequests, setPendingRequests] = useState(0);
  const [changingDuty, setChangingDuty] = useState(false);
  const [dutyStatus, setDutyStatus] = useState<DutyStatus>(user?.duty_status ?? 'on_duty');
  const [sandboxEnabled, setSandboxEnabled] = useState(() => localStorage.getItem(SANDBOX_MODE_KEY) === 'on');
  const sandbox = isAdmin && sandboxEnabled;
  const api = sandbox ? sandboxApi : normalApi;

  useEffect(() => { setDutyStatus(user?.duty_status ?? 'on_duty'); }, [user?.id, user?.duty_status]);

  const toggleDuty = async () => {
    if (sandbox || changingDuty) return;
    if (!user) return;
    setChangingDuty(true);
    const next: DutyStatus = dutyStatus === 'on_duty' ? 'off_duty' : 'on_duty';
    try {
      const updated = await withProgress(api.updateDutyStatus(user.id, next));
      setDutyStatus(updated.duty_status ?? next);
      toast(next === 'on_duty' ? 'You are now On Duty.' : 'You are now Off Duty.');
    } catch (err) {
      toast(err instanceof Error ? err.message : 'Could not update duty status.', 'err');
    } finally {
      setChangingDuty(false);
    }
  };

  useEffect(() => {
    if (!isAdmin) return;
    let active = true;
    const refreshBadges = () => {
      void api
        .listTickets({ scope: 'unassigned' })
        .then((tickets) => { if (active) setUnassigned(tickets.filter(needsAssignment).length); })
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
  }, [api, isAdmin, location.pathname, isUnassignedRoute]);

  const isStaff = user?.role === 'staff';

  const toggleSandbox = (enabled: boolean) => {
    setSandboxEnabled(enabled);
    localStorage.setItem(SANDBOX_MODE_KEY, enabled ? 'on' : 'off');
    if (enabled) navigate('/sandbox');
    else navigate('/tickets', { replace: true });
  };

  return (
    <div className={`shell${sandbox ? ' sandbox-mode' : ''}`}>
      <aside className={`rail${menuOpen ? ' expanded' : ''}`}>
        <div className="rail-brand">MyHanns
          <button type="button" aria-label="Toggle navigation" aria-expanded={menuOpen} onClick={() => setMenuOpen(!menuOpen)}>
            <i className="fa-solid fa-bars" />
          </button>
        </div>
        <div className="rail-menu">
          <small>Workspace</small>
          <nav className="sidebar__nav" onClick={() => setMenuOpen(false)}>
            {sandbox && (
              <NavLink to="/sandbox" className={({ isActive }) => `sidebar__link${isActive ? ' is-active' : ''}`} title="Demo setup">
                <i className="fa-solid fa-flask" aria-hidden="true" />
                <span className="label">Demo setup</span>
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
                {(sandbox || USE_MOCK) && (
                  <NavLink to="/residents" className={({ isActive }) => `sidebar__link${isActive ? ' is-active' : ''}`}>
                    <i className="fa-solid fa-house-user" aria-hidden="true" />
                    <span className="label">Residents</span>
                  </NavLink>
                )}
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

          <div className="rail-foot">
            {/* profile row + sign out row, aligned as two stacked rows */}
            <div className="who">
              <i className="fa-solid fa-circle-user" aria-hidden="true" />
              <span className="who__name">{user?.name}</span>
            </div>
            {isAdmin && !sandbox && <button className="sidebar-action" onClick={() => toggleSandbox(true)}><i className="fa-solid fa-flask" /> Sandbox Mode</button>}
            <button className={`duty-switch sidebar-action${dutyStatus === 'on_duty' ? ' is-on' : ''}`} disabled={sandbox || changingDuty} aria-busy={changingDuty} onClick={() => void toggleDuty()} title="Change duty availability">
              <i className="fa-solid fa-circle" aria-hidden="true" />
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
            <strong>Sandbox · Local demo data</strong>
            <button className="btn btn--ghost" onClick={() => toggleSandbox(false)}>Exit Sandbox</button>
          </div>
        )}
        <div className="route-sweep" key={`sweep-${sandbox}-${location.pathname}-${isUnassignedRoute}`} aria-hidden="true" />
        <div className="page-transition" key={`${sandbox}-${location.pathname}-${isUnassignedRoute}`}>
          <Outlet context={{ api, sandbox, unassigned, pendingRequests }} />
        </div>
      </main>
    </div>
  );
}
