import { createContext, useCallback, useContext, useEffect, useMemo, useState } from 'react';
import type { ReactNode } from 'react';
import Welcome from './components/Welcome';
import { withProgress, toast } from './util';
import { request } from './api/realApi';
import { api, USE_MOCK } from './api';
import { authStorage, clearStoredAuth, TOKEN_KEY, USER_KEY } from './api/keys';
import type { LoginResult } from './models';

type ProfileUpdate = Pick<LoginResult, 'name' | 'phone'> & { current?: string; password?: string };

interface AuthState {
  user: LoginResult | null;
  busy: boolean;
  isAdmin: boolean;
  login: (email: string, password: string, rememberMe: boolean) => Promise<void>;
  logout: () => void;
  refreshProfile: (signal: AbortSignal) => Promise<void>;
  updateProfile: (changes: ProfileUpdate) => Promise<void>;
}

const AuthContext = createContext<AuthState | null>(null);

function loadStored(): LoginResult | null {
  try {
    const storage = authStorage();
    const token = storage.getItem(TOKEN_KEY);
    const user = JSON.parse(storage.getItem(USER_KEY) ?? 'null');
    if (USE_MOCK && token && user?.role === 'admin' && user.name === 'Admin Alice') {
      user.name = 'Jia Ying';
      storage.setItem(USER_KEY, JSON.stringify(user));
    }
    return token && user && (USE_MOCK ? token !== 'cookie' : token === 'cookie') ? user : null;
  } catch {
    return null;
  }
}

export function AuthProvider({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<LoginResult | null>(() => loadStored());
  const [welcoming, setWelcoming] = useState(false);
  const dismissWelcome = useCallback(() => setWelcoming(false), []);
  const [busy, setBusy] = useState(false);

  const refreshProfile = useCallback(async (signal: AbortSignal) => {
    const profile = await request<Omit<LoginResult, 'token'>>('/me', { signal });
    if (signal.aborted) return;
    const updated = { ...profile, token: 'cookie' };
    authStorage().setItem(USER_KEY, JSON.stringify(updated));
    setUser(updated);
  }, []);

  const updateProfile = useCallback(async (changes: ProfileUpdate) => {
    const profile = await request<Omit<LoginResult, 'token'>>('/me', {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(changes),
    });
    const updated = { ...profile, token: 'cookie' };
    authStorage().setItem(USER_KEY, JSON.stringify(updated));
    setUser(updated);
  }, []);

  // keep storage in sync on multi-tab use
  useEffect(() => {
    const onStorage = (event: StorageEvent) => {
      if (!event.key || event.key === USER_KEY || event.key === TOKEN_KEY) setUser(loadStored());
    };
    window.addEventListener('storage', onStorage);
    return () => window.removeEventListener('storage', onStorage);
  }, []);

  const login = useCallback(async (email: string, password: string, rememberMe: boolean) => {
    setBusy(true);
    try {
      const result = await withProgress(api.login(email, password, rememberMe));
      if (result.role !== 'admin' && result.role !== 'staff') {
        throw new Error('Residents sign in from the mobile app.');
      }
      clearStoredAuth();
      const storage = rememberMe ? localStorage : sessionStorage;
      storage.setItem(USER_KEY, JSON.stringify(result));
      storage.setItem(TOKEN_KEY, result.token);
      setUser(result);
      if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) toast('Signed in successfully.');
      else setWelcoming(true);
    } finally {
      setBusy(false);
    }
  }, []);

  const logout = useCallback(() => {
    if (!USE_MOCK) void request('/auth/logout', {method:'POST'}).catch(() => toast('Could not revoke session. Close this browser.', 'err'));
    clearStoredAuth();
    setWelcoming(false);
    setUser(null);
  }, []);

  const isAdmin = user?.role === 'admin';
  const value = useMemo(() => ({
    user, busy, isAdmin, login, logout, refreshProfile, updateProfile,
  }), [user, busy, isAdmin, login, logout, refreshProfile, updateProfile]);
  return (
    <AuthContext.Provider value={value}>
      {children}
      {user && welcoming && <Welcome name={user.name} onDone={dismissWelcome} />}
    </AuthContext.Provider>
  );
}

export function useAuth(): AuthState {
  const ctx = useContext(AuthContext);
  if (!ctx) throw new Error('useAuth must be used inside AuthProvider.');
  return ctx;
}
