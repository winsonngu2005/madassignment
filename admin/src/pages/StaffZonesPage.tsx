import { useConfirmation } from '../components/Confirmation';
import { useLiveRefresh } from '../api/updates';
import {request} from '../api/realApi';
import { USE_MOCK } from '../api/config';
import { useCallback, useEffect, useMemo, useState } from 'react';
import { useWorkspace } from '../api/workspace';
import { PROFESSIONS, professionLabel } from '../api/professions';
import Modal, { DismissButton } from '../components/Modal';
import SlidingTabs from '../components/SlidingTabs';
import Dropdown from '../components/Dropdown';
import { useAuth } from '../auth';
import type { User, Zone } from '../models';
import { toast, withProgress } from '../util';

type ZoneTab = '' | 'A' | 'B';

const STAFF_NAME = /^[\p{L}][\p{L} .'-]*$/u;
const STAFF_EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function validStaffPhone(phone: string) {
  return /^\+?[\d\s()-]{7,20}$/.test(phone.trim()) && phone.replace(/\D/g, '').length >= 7;
}

export default function StaffZonesPage() {
  const [ask, confirmation] = useConfirmation();
  const { api, sandbox } = useWorkspace();
  const { user, isAdmin } = useAuth();
  const [staff, setStaff] = useState<User[]>([]);
  const [zoneTab, setZoneTab] = useState<ZoneTab>('');
  const [professionFilter, setProfessionFilter] = useState<string>('');
  const [dutyFilter, setDutyFilter] = useState<'' | 'on_duty' | 'off_duty'>('');

  // admin "Add" form
  const [addOpen, setAddOpen] = useState(false);
  const [addName, setAddName] = useState('');
  const [addEmail, setAddEmail] = useState('');
  const [password,setPassword] = useState('');
  const [addPhone, setAddPhone] = useState('');
  const [addZones, setAddZones] = useState<Zone[]>([]);
  const [addProfessions, setAddProfessions] = useState<string[]>([]);
  const [busy, setBusy] = useState(false);
  const [savingStaff, setSavingStaff] = useState<number | null>(null);
  const [editingStaff, setEditingStaff] = useState<{ id: number; name: string; email: string; phone: string; zones: Zone[]; professions: string[] } | null>(null);

  // staff self-edit (professions / zones of their own profile)
  const [myZones, setMyZones] = useState<Zone[]>([]);
  const [myProfessions, setMyProfessions] = useState<string[]>([]);
  const [selfBusy, setSelfBusy] = useState(false);
  const [selfLoaded, setSelfLoaded] = useState(false);

  const [loading, setLoading] = useState(true);
  const refresh = useCallback(() => {
    const list = isAdmin && !sandbox && !USE_MOCK ? request<User[]>('/admin/staff?include_inactive=1') : api.listStaff();
    return list
      .then((list) => {
        setStaff(list);
        const me = list.find((s) => s.id === user?.id);
        if (me) {
          setMyZones(me.zones);
          setMyProfessions(me.professions);
          setSelfLoaded(true);
        }
      })
      .catch(() => toast('Could not load staff coverage.', 'err'))
      .finally(() => setLoading(false));
  }, [api, user?.id, isAdmin, sandbox]);

  useEffect(() => {
    refresh();
  }, [refresh]);

  useLiveRefresh(refresh, loading || busy || !!confirmation || addOpen || !!editingStaff || savingStaff !== null || selfBusy || (!isAdmin && USE_MOCK));

  const toggleAddZone = (z: Zone) => {
    setAddZones((prev) => (prev.includes(z) ? prev.filter((x) => x !== z) : [...prev, z]));
  };
  const toggleAddProf = (p: string) => {
    setAddProfessions((prev) => (prev.includes(p) ? prev.filter((x) => x !== p) : [...prev, p]));
  };
  const toggleMyZone = (z: Zone) => {
    setMyZones((prev) => (prev.includes(z) ? prev.filter((x) => x !== z) : [...prev, z]));
  };
  const toggleMyProf = (p: string) => {
    setMyProfessions((prev) => (prev.includes(p) ? prev.filter((x) => x !== p) : [...prev, p]));
  };

  const closeAdd = () => {
    setAddOpen(false);
    setAddName('');
    setAddEmail('');
    setAddPhone(''); setPassword('');
    setAddZones([]);
    setAddProfessions([]);
  };

  const add = async () => {
    if (busy) return;
    if (!addName.trim() || !addEmail.trim() || !addPhone.trim()) {
      toast('Complete every required field, including phone number.', 'err');
      return;
    }
    if (!STAFF_NAME.test(addName.trim())) {
      toast('Enter a valid name using letters, spaces, apostrophes, periods or hyphens.', 'err');
      return;
    }
    if (!STAFF_EMAIL.test(addEmail.trim())) {
      toast('Enter a valid email address containing @ and a domain.', 'err');
      return;
    }
    if (!validStaffPhone(addPhone)) {
      toast('Enter a valid phone number with at least 7 digits.', 'err');
      return;
    }
    if (!addZones.length || !addProfessions.length) {
      toast('Pick at least one zone and one profession.', 'err');
      return;
    }
    setBusy(true);
    try {
      await withProgress(api.addStaff({
        name: addName.trim(),
        email: addEmail.trim(),
        phone: addPhone.trim(),
        password: sandbox || USE_MOCK ? 'password123' : password,
        professions: addProfessions,
        zones: addZones,
      }));
      closeAdd();
      refresh();
      toast('Staff added — they cover the selected zone(s) and profession(s).');
    } catch (err) {
      toast(err instanceof Error ? err.message : 'Failed to add staff.', 'err');
    } finally {
      setBusy(false);
    }
  };

  const saveSelf = async () => {
    if (!user) return;
    if (!myZones.length || !myProfessions.length) {
      toast('Pick at least one zone and one profession.', 'err');
      return;
    }
    setSelfBusy(true);
    try {
      await withProgress(api.updateStaff(user.id, { professions: myProfessions, zones: myZones }));
      refresh();
      toast('Saved — auto-assignment for your zone + profession re-matches immediately.');
    } catch (err) {
      toast(err instanceof Error ? err.message : 'Failed to save.', 'err');
    } finally {
      setSelfBusy(false);
    }
  };

  const saveStaffEdit = async () => {
    if (!editingStaff) return;
    if (!STAFF_NAME.test(editingStaff.name.trim())) { toast('Enter a valid name.', 'err'); return; }
    if (!STAFF_EMAIL.test(editingStaff.email.trim())) { toast('Enter a valid email address.', 'err'); return; }
    if (!validStaffPhone(editingStaff.phone)) { toast('Enter a valid phone number.', 'err'); return; }
    try {
      if (!editingStaff.zones.length || !editingStaff.professions.length) { toast('Select at least one zone and profession.', 'err'); return; }
      setSavingStaff(editingStaff.id);
      await withProgress(api.updateStaff(editingStaff.id, { name: editingStaff.name.trim(), email: editingStaff.email.trim(), phone: editingStaff.phone.trim(), zones: editingStaff.zones, professions: editingStaff.professions }));
      setEditingStaff(null);
      refresh();
      toast('Staff details updated.');
    } catch (err) { toast(err instanceof Error ? err.message : 'Could not update staff.', 'err'); }
    finally { setSavingStaff(null); }
  };

  const reactivate = async (id:number) => {
    if (sandbox || USE_MOCK || !isAdmin) return;
    setSavingStaff(id);
    try {
      await withProgress(request('/admin/staff/'+id, {method:'PATCH',headers:{'Content-Type':'application/json'},body:JSON.stringify({archived:false})}));
      refresh();
      toast('Worker reactivated.');
    } catch (e) { toast(e instanceof Error ? e.message : 'Could not reactivate worker.', 'err'); }
    finally { setSavingStaff(null); }
  };

  const removeStaff = async (staffId: number) => {
    const live = !sandbox && !USE_MOCK;
    const action = live ? 'Deactivate' : 'Delete';
    if (!await ask({
      title: action + ' worker?',
      subject: staff.find(member => member.id === staffId)?.name ?? 'Worker account',
      detail: live ? 'Reassign open tickets first. This worker will lose access.' : 'Active tickets will return to the unassigned pool.',
      action, tone: 'danger',
    })) return;
    try {
      setSavingStaff(staffId);
      await withProgress(api.deleteStaff(staffId));
      refresh();
      toast(sandbox || USE_MOCK ? 'Staff account deleted.' : 'Staff account deactivated.');
    } catch (err) { toast(err instanceof Error ? err.message : 'Could not delete staff.', 'err'); }
    finally { setSavingStaff(null); }
  };

  const visible = useMemo(() => {
    return staff.filter((s) => {
      if (zoneTab && !s.zones.includes(zoneTab)) return false;
      if (professionFilter && !s.professions.includes(professionFilter)) return false;
      if (dutyFilter && (s.duty_status ?? 'on_duty') !== dutyFilter) return false;
      return true;
    });
  }, [staff, zoneTab, professionFilter, dutyFilter]);

  return (
    <>
      {confirmation}
      <div className="page-head">
        <div className="left">
          <h1>{isAdmin ? 'Staff Zones' : 'My Zones'}</h1>
        </div>
        {isAdmin && (
          <button className="btn btn--primary" aria-haspopup="dialog" onClick={() => setAddOpen(true)}>
            <i className="fa-solid fa-plus" aria-hidden="true" /> Add staff
          </button>
        )}
      </div>

      {/* staff self-service: claim the zones/professions they cover */}
      {!isAdmin && USE_MOCK && selfLoaded && (
        <div className="card">
          <h2>My coverage</h2>
          <div className="field">
            <span className="lbl">Zones I cover (pick one or both)</span>
            <div className="chip-row">
              {(['A', 'B'] as Zone[]).map((z) => (
                <button
                  key={z}
                  type="button"
                  className={`chip${myZones.includes(z) ? ' is-on' : ''}`}
                  onClick={() => toggleMyZone(z)}
                >
                  Zone {z}
                </button>
              ))}
            </div>
          </div>
          <div className="field">
            <span className="lbl">My professions (multiple allowed)</span>
            <div className="chip-row">
              {PROFESSIONS.map((p) => (
                <button
                  key={p.code}
                  type="button"
                  className={`chip${myProfessions.includes(p.code) ? ' is-on' : ''}`}
                  onClick={() => toggleMyProf(p.code)}
                >
                  {p.label}
                </button>
              ))}
            </div>
          </div>
          <button className="btn btn--primary" disabled={selfBusy} aria-busy={selfBusy} onClick={() => void saveSelf()}>
            <i className="fa-solid fa-floppy-disk" aria-hidden="true" />
            Save my coverage
          </button>
        </div>
      )}

      {isAdmin && addOpen && (
        <Modal title="Add staff" busy={busy} onClose={closeAdd}>
          <form className="add-staff" onSubmit={event => { event.preventDefault(); void add(); }}>
            <fieldset disabled={busy}>
              {!sandbox && !USE_MOCK && <label className="field"><span className="lbl">Initial password</span><input type="password" required minLength={8} autoComplete="new-password" value={password} onChange={e=>setPassword(e.target.value)} /></label>}
              <div className="field">
                <label className="lbl" htmlFor="add-name">Name <b className="required-star">*</b></label>
                <input
                  id="add-name" type="text"
                  value={addName}
                  onChange={(e) => setAddName(e.target.value)}
                  placeholder="e.g. Technician Goh"
                  required
                />
              </div>
              <div className="field">
                <label className="lbl" htmlFor="add-email">Email <b className="required-star">*</b></label>
                <input
                  id="add-email" type="email"
                  value={addEmail}
                  onChange={(e) => setAddEmail(e.target.value)}
                  placeholder="e.g. goh@example.com"
                  required
                />
              </div>
              <div className="field">
                <label className="lbl" htmlFor="add-phone">Phone <b className="required-star">*</b></label>
                <input id="add-phone" type="tel" value={addPhone} onChange={(e) => setAddPhone(e.target.value)} placeholder="e.g. +6012-3456789" required />
              </div>
              <div className="field">
                <span className="lbl">Zones <b className="required-star">*</b></span>
                <div className="chip-row">
                  {(['A', 'B'] as Zone[]).map((z) => (
                    <button
                      key={z}
                      type="button"
                      className={`chip${addZones.includes(z) ? ' is-on' : ''}`}
                      aria-pressed={addZones.includes(z)}
                      onClick={() => toggleAddZone(z)}
                    >
                      Zone {z}
                    </button>
                  ))}
                </div>
              </div>
              <div className="field">
                <span className="lbl">Professions <b className="required-star">*</b></span>
                <div className="chip-row">
                  {PROFESSIONS.map((p) => (
                    <button
                      key={p.code}
                      type="button"
                      className={`chip${addProfessions.includes(p.code) ? ' is-on' : ''}`}
                      aria-pressed={addProfessions.includes(p.code)}
                      onClick={() => toggleAddProf(p.code)}
                    >
                      {p.label}
                    </button>
                  ))}
                </div>
              </div>
            </fieldset>
            <div className="modal-actions">
              <button type="submit" className="btn btn--primary" disabled={busy}>Add staff</button>
            </div>
          </form>
        </Modal>
      )}

      <div className="card">
        <h2>Staff coverage ({visible.length})</h2>

        {/* sub navbar: Zone A / Zone B + profession filter */}
        <div className="filterbar" style={{ marginBottom: 12 }}>
          <SlidingTabs className="subnav" label="Staff coverage by zone">
            <button
              type="button"
              className="subnav__btn" aria-pressed={zoneTab === ''}
              onClick={() => setZoneTab('')}
            >
              All
            </button>
            <button
              type="button"
              className="subnav__btn" aria-pressed={zoneTab === 'A'}
              onClick={() => setZoneTab('A')}
            >
              Zone A
            </button>
            <button
              type="button"
              className="subnav__btn" aria-pressed={zoneTab === 'B'}
              onClick={() => setZoneTab('B')}
            >
              Zone B
            </button>
          </SlidingTabs>
          <Dropdown
            value={professionFilter}
            onChange={(v) => setProfessionFilter(v)}
            ariaLabel="Filter by profession"
            options={[
              { value: '', label: 'All professions' },
              ...PROFESSIONS.map((p) => ({ value: p.code, label: p.label })),
            ]}
          />
          <Dropdown value={dutyFilter} onChange={(value) => setDutyFilter(value as '' | 'on_duty' | 'off_duty')} ariaLabel="Filter by duty status" options={[{ value: '', label: 'All duty statuses' }, { value: 'on_duty', label: 'On Duty' }, { value: 'off_duty', label: 'Off Duty' }]} />
        </div>

        {loading ? <div className="spinner" role="status">Loading staff…</div> : visible.length === 0 ? (
          <div className="empty">No staff match this filter.</div>
        ) : (
          <div className="table-wrap">
            <table className="tbl staff-table">
              <thead>
                <tr>
                  <th>Staff</th>
                  <th>Zones</th>
                  <th>Professions</th>
                  {(isAdmin || USE_MOCK) && <><th>Contact</th><th>Phone</th></>}
                  <th>Duty</th>
                  {isAdmin && <th>Actions</th>}
                </tr>
              </thead>
              <tbody>
                {visible.map((s) => (
                  <tr key={s.id} style={{ cursor: 'default' }}>
                    <td data-label="Staff" className="strong">{editingStaff?.id === s.id ? <input type="text" aria-label="Staff name" value={editingStaff.name} onChange={(e) => setEditingStaff({ ...editingStaff, name: e.target.value })} /> : s.name}</td>
                    <td data-label="Zones">
                      {editingStaff?.id === s.id ? <div className="chip-row">{(['A', 'B'] as Zone[]).map((z) => <button key={z} type="button" className={`chip${editingStaff.zones.includes(z) ? ' is-on' : ''}`} disabled={savingStaff !== null} onClick={() => setEditingStaff({ ...editingStaff, zones: editingStaff.zones.includes(z) ? editingStaff.zones.filter((zone) => zone !== z) : [...editingStaff.zones, z] })}>Zone {z}</button>)}</div> : s.zones.length ? (
                        s.zones.map((z) => (
                          <span key={z} className="zone-tag">
                            Zone {z}
                          </span>
                        ))
                      ) : (
                        '—'
                      )}
                    </td>
                    <td data-label="Professions">{editingStaff?.id === s.id ? <div className="chip-row">{PROFESSIONS.map((p) => <button key={p.code} type="button" className={`chip${editingStaff.professions.includes(p.code) ? ' is-on' : ''}`} disabled={savingStaff !== null} onClick={() => setEditingStaff({ ...editingStaff, professions: editingStaff.professions.includes(p.code) ? editingStaff.professions.filter((code) => code !== p.code) : [...editingStaff.professions, p.code] })}>{p.label}</button>)}</div> : s.professions.length ? s.professions.map(professionLabel).join(', ') : '—'}</td>
                    {(isAdmin || USE_MOCK) && <><td data-label="Contact" className="mono">
                      {editingStaff?.id === s.id ? <input aria-label="Staff email" type="email" value={editingStaff.email} onChange={(e) => setEditingStaff({ ...editingStaff, email: e.target.value })} /> : s.email}
                    </td>
                    <td data-label="Phone" className="mono">{editingStaff?.id === s.id ? <input aria-label="Staff phone" type="tel" value={editingStaff.phone} onChange={(e) => setEditingStaff({ ...editingStaff, phone: e.target.value })} /> : s.phone || '—'}</td></>}
                    <td data-label="Duty"><span className={`duty-status${s.archived || s.duty_status === 'off_duty' ? ' is-off' : ''}`}>{s.archived ? 'Deactivated' : s.duty_status === 'off_duty' ? 'Off Duty' : 'On Duty'}</span></td>
                    {isAdmin && (
                      <td data-label="Actions">
                        <div className="table-actions">
                          {s.archived && !sandbox && !USE_MOCK ? (
                            <button className="btn btn--sm btn--ghost" disabled={savingStaff !== null} onClick={() => void reactivate(s.id)}>Reactivate</button>
                          ) : editingStaff?.id === s.id ? (
                            <>
                              <button className="btn btn--sm btn--primary" disabled={savingStaff !== null} aria-busy={savingStaff === s.id} onClick={() => void saveStaffEdit()}>Save</button>
                              <DismissButton label="Discard staff edits" disabled={savingStaff !== null} onClose={() => setEditingStaff(null)} />
                            </>
                          ) : (
                            <>
                              <button className="btn btn--sm btn--ghost" disabled={savingStaff !== null} onClick={() => setEditingStaff({ id: s.id, name: s.name, email: s.email, phone: s.phone ?? '', zones: [...s.zones], professions: [...s.professions] })}>Edit</button>
                              <button className="btn btn--sm btn--danger" disabled={savingStaff !== null} aria-busy={savingStaff === s.id} onClick={() => void removeStaff(s.id)}>{sandbox || USE_MOCK ? 'Delete' : 'Deactivate'}</button>
                            </>
                          )}
                        </div>
                      </td>
                    )}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </>
  );
}
