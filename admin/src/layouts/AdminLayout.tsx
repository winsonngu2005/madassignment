import { useChangeSignal } from '../api/updates';
import {request} from '../api/realApi';
import { useCallback, useEffect, useState } from 'react';
import Welcome from '../components/Welcome';
import { NavLink, Outlet, useLocation, useNavigate } from 'react-router-dom';
import { api as normalApi, USE_MOCK } from '../api';
import { sandboxApi } from '../api/mock/mockApi';
import { useAuth } from '../auth';
import type { DutyStatus } from '../models';
import { needsAssignment } from '../queue';
import { toast, withProgress } from '../util';

const SANDBOX_MODE_KEY = 'myhanns_sandbox_mode';

export default function AdminLayout() {
  const { user, logout, isAdmin, refreshProfile } = useAuth();
  const navigate = useNavigate();
  const location = useLocation();
  const isUnassignedRoute = new URLSearchParams(location.search).get('scope') === 'unassigned';
  const [menuOpen, setMenuOpen] = useState(false);
  useEffect(() => {
    setMenuOpen(false);
    window.scrollTo(0, 0);
  }, [location.pathname, isUnassignedRoute]);
  const [unassigned, setUnassigned] = useState(0);
  const [stale,setStale] = useState(false);
  const [pendingRequests, setPendingRequests] = useState(0);
  const [changingDuty, setChangingDuty] = useState(false);
  const [dutyStatus, setDutyStatus] = useState<DutyStatus>(user?.duty_status ?? 'on_duty');
  const [sandboxEnabled, setSandboxEnabled] = useState(() => localStorage.getItem(SANDBOX_MODE_KEY) === 'on');
  const sandbox = isAdmin && sandboxEnabled;
  const revision = useChangeSignal(sandbox || USE_MOCK);
  const [switching, setSwitching] = useState(false);
  const finishSwitch = useCallback(() => setSwitching(false), []);
  const api = sandbox ? sandboxApi : normalApi;

  useEffect(() => { setDutyStatus(user?.duty_status ?? 'on_duty'); }, [user?.id, user?.duty_status]);

  useEffect(() => {
    if (sandbox || USE_MOCK || changingDuty || !user) return;
    const controller = new AbortController();
    // The API handles expired sessions. Keep the current profile on transient failures.
    void refreshProfile(controller.signal).catch(() => undefined);
    return () => controller.abort();
  }, [sandbox, changingDuty, user?.id, revision, refreshProfile]);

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
      if (document.hidden) return;
      if (!sandbox && !USE_MOCK) {
        void request<{unassigned:number;requests:number}>('/admin/counts').then(data => {
          if(active){setUnassigned(data.unassigned);setPendingRequests(data.requests);setStale(false);}
        }).catch(()=>{if(active)setStale(true);});
        return;
      }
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
    window.addEventListener('queuechange', refreshBadges);

    return () => {
      active = false;
      window.removeEventListener('queuechange', refreshBadges);
    };
  }, [api, sandbox, isAdmin, revision, location.pathname, isUnassignedRoute]);

  const isStaff = user?.role === 'staff';

  const toggleSandbox = (enabled: boolean) => {
    if (switching) return;
    localStorage.setItem(SANDBOX_MODE_KEY, enabled ? 'on' : 'off');
    setSwitching(!window.matchMedia('(prefers-reduced-motion: reduce)').matches);
    setSandboxEnabled(enabled);
    setMenuOpen(false);
    if (enabled) navigate('/sandbox');
    else navigate('/tickets', { replace: true });
  };

  return (
    <div className={`shell${sandbox ? ' sandbox-mode' : ''}`}>
      <aside className={`rail${menuOpen ? ' expanded' : ''}`}>
        <div className="rail-brand">
          <div className="rail-identity">
            <div><img src="/images/myhanns-heart.png" alt="" /> MyHanns</div>
            <p>Welcome back,</p>
            <div className="rail-profile">
              <strong>{user?.name}</strong>
              <span className={isAdmin ? 'role-badge role-badge--admin' : 'role-badge role-badge--worker'}>{isAdmin ? 'Admin' : 'Worker'}</span>
            </div>
          </div>
          <button type="button" aria-label="Toggle navigation" aria-expanded={menuOpen} onClick={() => setMenuOpen(!menuOpen)}>
            <i className="fa-solid fa-bars" />
          </button>
        </div>
        <div className="rail-menu">
          <small>{sandbox ? 'Sandbox workspace' : 'Workspace'}</small>
          <nav className="sidebar__nav" onClick={() => setMenuOpen(false)}>
            {sandbox && (
              <NavLink to="/sandbox" className={({ isActive }) => `sidebar__link${isActive ? ' is-active' : ''}`} title="Demo setup">
                <i className="fa-solid fa-flask" aria-hidden="true" />
                <span className="label">Demo setup</span>
              </NavLink>
            )}
            <NavLink to="/statistics" className={({ isActive }) => `sidebar__link${isActive ? ' is-active' : ''}`} title="Dashboard"><i className="fa-solid fa-chart-simple" aria-hidden="true" /><span className="label">Dashboard</span></NavLink>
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
                {!sandbox && !USE_MOCK && <NavLink to="/community" className="sidebar__link"><i className="fa-solid fa-bullhorn" />Community</NavLink>}
                {(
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
            {isAdmin && <button className="sidebar-action mode-switch" onClick={() => toggleSandbox(!sandbox)}>
              <i className="fa-solid fa-flask" aria-hidden="true" />
              {sandbox ? 'Exit Sandbox' : 'Enter Sandbox'}
            </button>}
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
        {stale && !sandbox && <button className="btn" onClick={()=>window.dispatchEvent(new Event("queuechange"))}>Counts unavailable. Retry</button>}
        {sandbox && (
          <div className="sandbox-banner">
            <strong><i className="fa-solid fa-flask" aria-hidden="true" /> Sandbox mode</strong>
            <span>Local demo data</span>
          </div>
        )}
        <div className="route-sweep" key={`sweep-${sandbox}-${location.pathname}-${isUnassignedRoute}`} aria-hidden="true" />
        <div className="page-transition" key={`${sandbox}-${location.pathname}-${isUnassignedRoute}`}>
          <Outlet context={{ api, sandbox, revision, unassigned, pendingRequests }} />
        </div>
      </main>
      {switching && <Welcome mode={sandbox ? 'sandbox' : 'normal'} onDone={finishSwitch} />}
    </div>
  );
}
