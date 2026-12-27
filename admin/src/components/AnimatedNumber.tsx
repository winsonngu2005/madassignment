import { useEffect, useRef, useState } from 'react';

export default function AnimatedNumber({ value, precision = 0 }: {
  value: number;
  precision?: number;
}) {
  const current = useRef(0);
  const widest = useRef(0);
  const [shown, setShown] = useState(0);
  useEffect(() => {
    const preference = window.matchMedia('(prefers-reduced-motion: reduce)');
    const from = current.current;
    let frame = 0;
    let start: number | undefined;
    function finish() {
      cancelAnimationFrame(frame);
      current.current = value;
      setShown(value);
    }
    function update(now: number) {
      start ??= now;
      const progress = Math.min(1, (now - start) / 460);
      current.current = progress === 1 ? value : from + (value - from) * (1 - (1 - progress) ** 3);
      setShown(current.current);
      if (progress < 1) frame = requestAnimationFrame(update);
    }
    if (preference.matches || from === value) finish();
    else frame = requestAnimationFrame(update);
    const onPreference = () => { if (preference.matches) finish(); };
    preference.addEventListener('change', onPreference);
    return () => {
      cancelAnimationFrame(frame);
      preference.removeEventListener('change', onPreference);
    };
  }, [value]);

  const digits = Math.max(widest.current, value.toFixed(precision).length);
  useEffect(() => { widest.current = digits; }, [digits]);
  const formatted = (number: number) => String(Number(number.toFixed(precision)));
  return (
    <span className="animated-number" style={{ minWidth: `${digits}ch` }}>
      <span aria-hidden="true">{formatted(shown)}</span>
      <span className="visually-hidden">{formatted(value)}</span>
    </span>
  );
}
