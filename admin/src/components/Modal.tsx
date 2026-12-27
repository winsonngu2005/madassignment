import { useEffect, useId, useRef, type ReactNode } from 'react';

export function DismissButton({ label, onClose, disabled = false }: {
  label: string;
  onClose: () => void;
  disabled?: boolean;
}) {
  return (
    <button type="button" className="btn btn--ghost modal-close" aria-label={label} title={label} onClick={onClose} disabled={disabled}>
      <i className="fa-solid fa-xmark" aria-hidden="true" />
    </button>
  );
}

export default function Modal({
  busy = false,
  title,
  headingDetails,
  children,
  onClose,
  className,
  closeLabel = 'Close dialog',
}: {
  busy?: boolean;
  title: string;
  headingDetails?: ReactNode;
  children: ReactNode;
  onClose: () => void;
  className?: string;
  closeLabel?: string;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const heading = useId();
  const titleElement = <h2 id={heading}>{title}</h2>;
  useEffect(() => {
    const dialog = ref.current!;
    dialog.showModal();
    return () => dialog.close();
  }, []);

  return (
    <dialog aria-busy={busy} className={className ? `modal ${className}` : 'modal'} ref={ref} aria-labelledby={heading}
      onCancel={event => {
        event.preventDefault();
        if (!busy && !ref.current?.querySelector('[aria-haspopup="listbox"][aria-expanded="true"]')) onClose();
      }}>
      <header className="modal-heading">
        {headingDetails ? (
          <div className="modal-heading__group">{titleElement}{headingDetails}</div>
        ) : titleElement}
        <DismissButton label={closeLabel} onClose={onClose} disabled={busy} />
      </header>
      {children}
    </dialog>
  );
}
