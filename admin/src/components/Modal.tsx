import { useEffect, useId, useRef, type ReactNode } from 'react';

export default function Modal({
  busy = false,
  title,
  children,
  onClose,
}: {
  busy?: boolean;
  title: string;
  children: ReactNode;
  onClose: () => void;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const heading = useId();
  useEffect(() => {
    const dialog = ref.current!;
    dialog.showModal();
    return () => dialog.close();
  }, []);

  return (
    <dialog aria-busy={busy} className="modal" ref={ref} aria-labelledby={heading}
      onCancel={event => {
        event.preventDefault();
        if (!busy && !ref.current?.querySelector('[aria-expanded="true"]')) onClose();
      }}>
      <h2 id={heading}>{title}</h2>
      {children}
    </dialog>
  );
}
