import { useEffect, useId, useLayoutEffect, useRef, useState } from 'react';

export interface DropdownOption<T extends string | number> {
  value: T;
  label: string;
}

// Keep FormData in sync even when options arrive after the form mounts.
export function FormDropdown<T extends string | number>({ name, label, options, defaultValue }: {
  name: string;
  label: string;
  options: DropdownOption<T>[];
  defaultValue?: T;
}) {
  const [choice, setChoice] = useState(defaultValue);
  const value = options.find(o => o.value === choice)?.value ?? options[0]?.value;
  return <div className="field">
    <span className="lbl">{label}</span>
    <input type="hidden" name={name} value={value ?? ''} />
    <Dropdown ariaLabel={label} value={value} options={options} onChange={setChoice} />
  </div>;
}

export default function Dropdown<T extends string | number>({
  value,
  options,
  onChange,
  ariaLabel,
  placeholder,
  width,
}: {
  value: T | undefined;
  options: DropdownOption<T>[];
  onChange: (v: T) => void;
  ariaLabel?: string;
  placeholder?: string;
  width?: number;
}) {
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  const list = useRef<HTMLUListElement>(null);
  const listId = useId();

  // The top layer keeps menus inside native dialogs above scrollable content.
  useLayoutEffect(() => {
    const menu = list.current;
    const button = ref.current?.querySelector('button');
    if (!open || !menu || !button || !menu.showPopover) return;
    menu.popover = 'manual';
    menu.showPopover();
    const position = () => {
      const rect = button.getBoundingClientRect();
      const below = window.innerHeight - rect.bottom - 14;
      const above = rect.top - 14;
      const width = Math.min(Math.max(rect.width, 150), window.innerWidth - 16);
      menu.style.width = width + 'px';
      menu.style.left = Math.max(8, Math.min(rect.left, window.innerWidth - width - 8)) + 'px';
      const up = below < Math.min(menu.scrollHeight + 2, 280) && above > below;
      menu.style.maxHeight = Math.min(280, Math.max(0, up ? above : below)) + 'px';
      menu.style.top = (up ? rect.top - menu.offsetHeight - 6 : rect.bottom + 6) + 'px';
    };
    position();
    menu.querySelector('.is-selected')?.scrollIntoView({ block: 'nearest' });
    window.addEventListener('resize', position);
    window.addEventListener('scroll', position, true);
    return () => {
      window.removeEventListener('resize', position);
      window.removeEventListener('scroll', position, true);
      if (menu.matches(':popover-open')) menu.hidePopover();
    };
  }, [open]);

  useEffect(() => {
    if (!open) return;
    const onDoc = (e: MouseEvent) => {
      if (ref.current && !ref.current.contains(e.target as Node)) setOpen(false);
    };
    const onEsc = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setOpen(false);
    };
    document.addEventListener('mousedown', onDoc);
    document.addEventListener('keydown', onEsc);
    return () => {
      document.removeEventListener('mousedown', onDoc);
      document.removeEventListener('keydown', onEsc);
    };
  }, [open]);

  const current = options.find((o) => o.value === value);
  const label = current?.label ?? placeholder ?? options[0]?.label ?? '—';

  return (
    <div className="dd" onKeyDown={event => {
      const trigger = ref.current?.querySelector('button');
      if (event.key === 'Escape' && open) {
        event.preventDefault();
        setOpen(false);
        trigger?.focus();
      }
      if (event.key === 'Tab') setOpen(false);
      if (!['ArrowUp', 'ArrowDown'].includes(event.key)) return;
      event.preventDefault();
      setOpen(true);
      const direction = event.key === 'ArrowDown' ? 1 : -1;
      requestAnimationFrame(() => {
        const items = Array.from(ref.current?.querySelectorAll<HTMLElement>('[role=option]') ?? []);
        const index = items.findIndex(item => item === document.activeElement);
        const next = index < 0 ? (current ? options.indexOf(current) : 0) : (index + direction + items.length) % items.length;
        items[next]?.focus();
      });
    }} ref={ref} style={width ? { width } : undefined}>
      <button
        type="button"
        className={`dd-btn${open ? ' is-open' : ''}`}
        onClick={() => setOpen((o) => !o)}
        aria-haspopup="listbox"
        aria-expanded={open}
        aria-controls={open ? listId : undefined}
        disabled={!options.length}
        title={label}
        aria-label={ariaLabel}
      >
        <span className="dd-btn__label">{label}</span>
        <span className="dd-btn__arrow" aria-hidden="true" />
      </button>
      {open && (
        <ul ref={list} id={listId} className="dd-list" role="listbox" aria-label={ariaLabel}>
          {options.map((o) => (
            <li
              key={String(o.value)}
              role="option"
              tabIndex={-1}
              onKeyDown={event => {
                if (event.key === 'Enter' || event.key === ' ') {
                  event.preventDefault();
                  event.currentTarget.click();
                  ref.current?.querySelector('button')?.focus();
                }
              }}
              aria-selected={o.value === value}
              className={`dd-option${o.value === value ? ' is-selected' : ''}`}
              onClick={() => {
                onChange(o.value);
                setOpen(false);
                ref.current?.querySelector('button')?.focus({ preventScroll: true });
              }}
            >
              {o.label}
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
