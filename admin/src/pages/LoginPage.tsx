import { FormEvent, PointerEvent, useCallback, useEffect, useRef, useState } from 'react';
import { Navigate } from 'react-router-dom';
import { useAuth } from '../auth';
import { asset } from '../assets';

export default function LoginPage() {
  const { user, busy, login } = useAuth();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState('');
  const [showPw, setShowPw] = useState(false);
  const [rememberMe, setRememberMe] = useState(false);
  const [typedTitle, setTypedTitle] = useState('');
  const overlayRef = useRef<HTMLCanvasElement>(null);
  const photoRef = useRef<HTMLDivElement>(null);
  const pointerRef = useRef<{ x: number; y: number } | null>(null);

  const paintOverlay = useCallback(() => {
    const photo = photoRef.current;
    const canvas = overlayRef.current;
    if (!photo || !canvas) return;
    const { width, height } = photo.getBoundingClientRect();
    const dpr = window.devicePixelRatio || 1;
    const pixelWidth = Math.round(width * dpr);
    const pixelHeight = Math.round(height * dpr);
    if (canvas.width !== pixelWidth) canvas.width = pixelWidth;
    if (canvas.height !== pixelHeight) canvas.height = pixelHeight;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.globalCompositeOperation = 'source-over';
    ctx.clearRect(0, 0, width, height);
    ctx.fillStyle = 'rgba(10, 14, 26, 0.3)';
    ctx.fillRect(0, 0, width, height);
    if (pointerRef.current) {
      ctx.globalCompositeOperation = 'destination-out';
      ctx.beginPath();
      ctx.arc(pointerRef.current.x, pointerRef.current.y, 110, 0, Math.PI * 2);
      ctx.fill();
    }
  }, []);

  useEffect(() => {
    const title = 'MyHanns';
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
      setTypedTitle(title);
      return;
    }
    let index = 0;
    const timer = window.setInterval(() => {
      index += 1;
      setTypedTitle(title.slice(0, index));
      if (index >= title.length) window.clearInterval(timer);
    }, 130);
    return () => window.clearInterval(timer);
  }, []);

  useEffect(() => {
    const photo = photoRef.current;
    if (!photo) return;
    paintOverlay();
    const observer = new ResizeObserver(paintOverlay);
    observer.observe(photo);
    return () => observer.disconnect();
  }, [paintOverlay]);

  const eraseOverlay = (event: PointerEvent<HTMLDivElement>) => {
    const photo = photoRef.current;
    if (!photo || event.pointerType !== 'mouse' || window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const bounds = photo.getBoundingClientRect();
    pointerRef.current = { x: event.clientX - bounds.left, y: event.clientY - bounds.top };
    paintOverlay();
  };

  const pointerLeave = () => {
    pointerRef.current = null;
    paintOverlay();
  };

  if (user) return <Navigate to="/statistics" replace />;

  const onSubmit = async (e: FormEvent) => {
    e.preventDefault();
    setError('');
    try {
      await login(email.trim(), password, rememberMe);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Sign-in failed.');
    }
  };

  return (
    <main className="login-wrap">
      <div className="login-brand">
        <img src={asset('images/myhanns-heart.png')} alt="MyHanns" />
        <span aria-hidden="true">{typedTitle}<i className="type-caret" /></span>
      </div>

      <section className="login-panel" aria-labelledby="login-heading">
        <form className="login-form" onSubmit={onSubmit}>
          <h1 id="login-heading">Welcome back</h1>
          <p className="login-description">Admin Control Panel</p>
          {error && <div className="err-box" role="alert">{error}</div>}

          <div className="login-field">
            <input
              id="login-email"
              name="email"
              type="email"
              placeholder="Email"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              autoComplete="username"
              required
            />
            <label htmlFor="login-email">Email</label>
          </div>

          <div className="login-field pw-wrap">
            <input
              id="login-password"
              name="password"
              type={showPw ? 'text' : 'password'}
              placeholder="Password"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              autoComplete="current-password"
              required
            />
            <label htmlFor="login-password">Password</label>
            <button
              type="button"
              className="pw-toggle"
              onPointerDown={(event) => event.preventDefault()}
              onClick={() => setShowPw((s) => !s)}
              aria-label={showPw ? 'Hide password' : 'Show password'}
              title={showPw ? 'Hide password' : 'Show password'}
            >
              <i className={`fa-solid ${showPw ? 'fa-eye' : 'fa-eye-slash'}`} aria-hidden="true" />
            </button>
          </div>

          <label className="login-remember">
            <span className="login-remember__box">
              <input type="checkbox" checked={rememberMe} onChange={event => setRememberMe(event.target.checked)} />
              <svg aria-hidden="true" viewBox="0 0 17 17">
                <path d="M4 8.8 L7 11.5 L13 5.5" pathLength="1" />
              </svg>
            </span>
            Remember me
          </label>

          <button className="btn login-btn" type="submit" disabled={busy} aria-busy={busy}>
            {busy ? 'Signing in…' : 'Sign In'}
          </button>
        </form>
      </section>

      <div className="login-photo" ref={photoRef} aria-hidden="true"
        onPointerEnter={eraseOverlay} onPointerMove={eraseOverlay} onPointerLeave={pointerLeave}>
        <img src={asset('images/hanns.jpg')} alt="" />
        <canvas ref={overlayRef} className="login-photo__overlay" />
      </div>
    </main>
  );
}
