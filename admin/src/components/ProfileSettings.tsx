import { useId, useRef, useState, type FormEvent } from 'react';
import { useAuth } from '../auth';
import { toast, withProgress } from '../util';
import Modal from './Modal';

export default function ProfileSettings({ onClose }: { onClose: () => void }) {
  const { user, updateProfile } = useAuth();
  const [busy, setBusy] = useState(false);
  const [changingPassword, setChangingPassword] = useState(false);
  const [error, setError] = useState('');
  const passwordFieldsId = useId();
  const passwordFields = useRef<HTMLFieldSetElement>(null);
  if (!user) return null;

  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy) return;
    setError('');

    const fields = new FormData(event.currentTarget);
    const name = String(fields.get('name') ?? '').trim();
    const phone = String(fields.get('phone') ?? '').trim();
    if (!name) {
      setError('Enter your full name.');
      return;
    }
    const changes: Parameters<typeof updateProfile>[0] = { name, phone };
    if (changingPassword) {
      const current = String(fields.get('current') ?? '');
      const password = String(fields.get('password') ?? '');
      const confirmation = String(fields.get('confirmation') ?? '');
      const bytes = new TextEncoder().encode(password).length;
      if (!current || bytes < 8 || bytes > 72) {
        setError('Enter your current password and a new password of 8 to 72 bytes.');
        return;
      }
      if (password !== confirmation) {
        setError('The new passwords do not match.');
        return;
      }
      changes.current = current;
      changes.password = password;
    }

    setBusy(true);
    try {
      await withProgress(updateProfile(changes));
      onClose();
      toast(changingPassword ? 'Profile and password updated.' : 'Profile updated.');
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not save your profile.');
    } finally {
      setBusy(false);
    }
  }

  return (
    <Modal busy={busy} title="Profile settings" closeLabel="Close profile settings" onClose={onClose}>
      <form onSubmit={save}>
        {error && <div className="err-box" role="alert">{error}</div>}
        <fieldset className="profile-settings-fields" disabled={busy}>
          <label className="field">
            <span className="lbl">Email</span>
            <input type="email" value={user.email} autoComplete="username" readOnly />
          </label>
          <label className="field">
            <span className="lbl">Full name</span>
            <input type="text" name="name" defaultValue={user.name} autoComplete="name" maxLength={100} required />
          </label>
          <label className="field">
            <span className="lbl">Phone (optional)</span>
            <input name="phone" type="tel" defaultValue={user.phone ?? ''} autoComplete="tel" maxLength={25} />
          </label>
          <div className="field profile-password-choice">
            <button type="button" className={`dd-btn${changingPassword ? ' is-open' : ''}`}
              aria-expanded={changingPassword} aria-controls={passwordFieldsId}
              onClick={() => {
                if (changingPassword) {
                  passwordFields.current?.querySelectorAll('input').forEach(input => { input.value = ''; });
                }
                setChangingPassword(open => !open);
                setError('');
              }}>
              <span>Change password</span>
              <i className="fa-solid fa-chevron-down" aria-hidden="true" />
            </button>
          </div>
          <div id={passwordFieldsId} className="profile-password-expander" data-open={changingPassword} aria-hidden={!changingPassword}>
            <div className="profile-password-clip">
              <fieldset ref={passwordFields} className="profile-password-fields" disabled={!changingPassword || busy}>
                <label className="field">
                  <span className="lbl">Current password</span>
                  <input name="current" type="password" autoComplete="current-password" required />
                </label>
                <label className="field">
                  <span className="lbl">New password</span>
                  <input name="password" type="password" autoComplete="new-password" minLength={8} required />
                </label>
                <label className="field">
                  <span className="lbl">Confirm new password</span>
                  <input name="confirmation" type="password" autoComplete="new-password" required />
                </label>
              </fieldset>
            </div>
          </div>
        </fieldset>
        <div className="modal-actions">
          <button type="submit" className="btn btn--primary" disabled={busy}>Save</button>
        </div>
      </form>
    </Modal>
  );
}
