import { useLayoutEffect, useRef } from 'react';

export default function Welcome({ name, onDone }: { name: string; onDone: () => void }) {
  const ref = useRef<HTMLDialogElement>(null);
  useLayoutEffect(() => {
    const dialog = ref.current!;
    dialog.showModal();
    // A fallback also releases focus if CSS animations are interrupted.
    const fallback = window.setTimeout(onDone, 2200);
    return () => {
      window.clearTimeout(fallback);
      dialog.close();
    };
  }, [onDone]);

  return (
    <dialog className="welcome" ref={ref} aria-labelledby="welcome-title"
      onCancel={onDone} onAnimationEnd={event => {
        if (event.animationName === 'welcome-reveal') onDone();
      }}>
      <div className="welcome-logo"><img src="/images/myhanns-heart.png" alt="MyHanns" /></div>
      <h1 id="welcome-title">Welcome, {name}</h1>
      <div className="welcome-track" aria-hidden="true" />
    </dialog>
  );
}
