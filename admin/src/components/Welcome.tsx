import { useLayoutEffect, useRef } from 'react';
import { asset } from '../assets';

type WelcomeProps = { onDone: () => void } & (
  { mode?: 'login'; name: string } | { mode: 'sandbox' | 'normal'; name?: never }
);

export default function Welcome({ mode = 'login', name, onDone }: WelcomeProps) {
  const entering = mode === 'sandbox';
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
    <dialog className={`welcome welcome--${mode}`} ref={ref} aria-labelledby="welcome-title"
      onCancel={onDone} onAnimationEnd={event => {
        if (event.animationName === 'welcome-reveal') onDone();
      }}>
      {mode === 'login' ? <>
        <div className="welcome-logo"><img src={asset('images/myhanns-heart.png')} alt="MyHanns" /></div>
        <h1 id="welcome-title">Welcome, {name}</h1>
      </> : <>
        <div className="welcome-logo mode-emblem" aria-hidden="true">
          <i className={`fa-solid ${entering ? 'fa-flask' : 'fa-house'}`} />
          <span /><span /><span />
        </div>
        <div>
          <h1 id="welcome-title">{entering ? 'Entering Sandbox' : 'Exiting Sandbox'}</h1>
          <p>{entering ? 'Opening local demo data' : 'Returning to your workspace'}</p>
        </div>
      </>}
      <div className="welcome-track" aria-hidden="true" />
    </dialog>
  );
}
