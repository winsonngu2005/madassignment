// Supabase 传输层：把原来打 PHP 的路径翻译成 rpc 与表操作。
// 界面、auth、统计的代码都不改，只换这一层。

import { createClient, FunctionsHttpError } from '@supabase/supabase-js';
import { ApiError } from './errors';
import { authStorage, USER_KEY } from './keys';

type Data = Record<string, any>;

const url = import.meta.env.VITE_SUPABASE_URL ?? 'https://vmufmhxlkzsnlqawizlk.supabase.co';
const key = import.meta.env.VITE_SUPABASE_KEY ?? 'sb_publishable_l5Lma8tbeyqWBeWebUBKCw_ohowrH2f';

export const sb = createClient(url, key, {
  auth: { persistSession: true, autoRefreshToken: true, storageKey: 'myhanns-admin-session' },
});

const STATUS: Record<string, number> = {
  '28000': 401,
  '42501': 403,
  '22023': 400,
  '22007': 400,
  '22P02': 400,
  '23514': 400,
  '23505': 409,
  P0002: 404,
  '40001': 409,
  '0A000': 501,
};

function fail(error: { message?: string; code?: string } | null, fallback = 'Request failed.', httpStatus?: number): never {
  const status = httpStatus === 401 ? 401 : (STATUS[error?.code ?? ''] ?? 500);
  const message = error?.message?.trim();
  if (error?.code === '0A000' && message?.startsWith('Action not ported yet:')) {
    throw new ApiError('The Supabase ticket workflow update is required for this action.', status);
  }
  throw new ApiError(message || fallback, status);
}

function id(value: string): number | string {
  const n = Number(value);
  return Number.isFinite(n) && String(n) === value ? n : value;
}

async function rpc<T>(name: string, params: Data = {}): Promise<T> {
  const { data, error, status } = await sb.rpc(name, params);
  if (error) fail(error, `Call to ${name} failed.`, status);
  return data as T;
}

async function saveAccount<T>(kind: 'staff' | 'resident', profile: Data, accountId?: string): Promise<T> {
  const { data, error } = await sb.functions.invoke<T>('admin-accounts', {
    body: { kind, id: accountId, profile },
  });
  if (error instanceof FunctionsHttpError) {
    const response = error.context as Response;
    const body = await response.json().catch(() => null);
    throw new ApiError(body?.message ?? 'Could not save the account.', response.status);
  }
  if (error) throw new ApiError(error.message, 500);
  return data as T;
}

// ---------- 照片签名 ----------

function isPath(value: unknown): value is string {
  return typeof value === 'string' && value.length > 0 && !/^https?:/i.test(value) && !value.startsWith('blob:');
}

async function signPaths(paths: string[]): Promise<Map<string, string>> {
  const map = new Map<string, string>();
  const unique = [...new Set(paths.filter(isPath))];
  if (!unique.length) return map;
  const { data, error } = await sb.storage.from('tickets').createSignedUrls(unique, 3600);
  if (error) return map;
  (data ?? []).forEach((entry) => {
    if (entry.path && entry.signedUrl) map.set(entry.path, entry.signedUrl);
  });
  return map;
}

async function signTicket(ticket: Data): Promise<void> {
  const photos: unknown[] = Array.isArray(ticket.photo_urls) ? ticket.photo_urls : [];
  const map = await signPaths(photos.filter(isPath));
  ticket.photo_urls = photos.map((p) => (isPath(p) ? map.get(p) ?? p : p)).filter((p) => typeof p === 'string' && p.length > 0);
}

async function signLogs(logs: Data[]): Promise<void> {
  const paths: string[] = [];
  logs.forEach((log) => {
    const photos: unknown[] = Array.isArray(log.photo_urls) ? log.photo_urls : [];
    photos.filter(isPath).forEach((p) => paths.push(p));
  });
  const map = await signPaths(paths);
  logs.forEach((log) => {
    const photos: unknown[] = Array.isArray(log.photo_urls) ? log.photo_urls : [];
    log.photo_urls = photos.map((p) => (isPath(p) ? map.get(p) ?? p : p)).filter((p) => typeof p === 'string' && p.length > 0);
    if (log.note == null) log.note = '';
  });
}

async function bundleOf(value: unknown): Promise<Data> {
  const bundle = (value ?? {}) as Data;
  const ticket = (bundle.ticket ?? {}) as Data;
  const logs = ((bundle.logs ?? []) as Data[]).map((log) => ({ ...log }));
  await signTicket(ticket);
  await signLogs(logs);
  return { ...bundle, ticket, logs };
}

// ---------- 当前用户 ----------

async function me(extra: Data = {}): Promise<Data> {
  const row = await rpc<Data>('me');
  return { ...row, ...extra };
}

// ---------- 主路由 ----------

export async function supabaseRequest<T>(path: string, init: RequestInit = {}): Promise<T> {
  const verb = (init.method ?? 'GET').toUpperCase();
  const [route, query] = path.split('?');
  const params = new URLSearchParams(query ?? '');
  const body = typeof init.body === 'string' ? safeJson(init.body) : init.body instanceof FormData ? init.body : null;

  // ---- 会话 ----
  if (route === '/admin/login') {
    const payload = (body ?? {}) as Data;
    const { data, error } = await sb.auth.signInWithPassword({
      email: String(payload.email ?? ''),
      password: String(payload.password ?? ''),
    });
    if (error) fail({ message: error.message, code: error.status === 400 ? '28000' : '' }, 'Wrong email or password.');
    if (!data.session) throw new ApiError('Wrong email or password.', 401);
    try {
      const profile = await me();
      if (profile.archived === true) throw new ApiError('This account has been deactivated.', 401);
      if (profile.role !== 'admin' && profile.role !== 'staff') {
        throw new ApiError('Residents sign in from the mobile app.', 403);
      }
      return { ...profile, token: 'cookie' } as T;
    } catch (error) {
      await sb.auth.signOut().catch(() => undefined);
      throw error;
    }
  }

  if (route === '/auth/logout') {
    await sb.auth.signOut();
    return undefined as T;
  }

  if (route === '/me') {
    if (verb === 'GET') return (await me()) as T;
    const payload = (body ?? {}) as Data;
    if (payload.current && payload.password) {
      const who = await sb.auth.getUser();
      const { error: check } = await sb.auth.signInWithPassword({
        email: String(payload.email ?? who.data.user?.email ?? ''),
        password: String(payload.current),
      });
      if (check) throw new ApiError('Current password is wrong.', 403);
      const { error } = await sb.auth.updateUser({ password: String(payload.password) });
      if (error) fail(error);
    }
    const profile = await rpc<Data>('update_me', {
      p_name: payload.name ?? '',
      p_phone: payload.phone ?? null,
      p_alerts: payload.alerts ?? null,
    });
    return profile as T;
  }

  if (route === '/changes') return (await rpc<string>('change_revision')) as T;

  // ---- 工单 ----
  if (route === '/admin/tickets') {
    const rows = await rpc<Data[]>('list_tickets', { p_scope: null });
    const me = (() => {
      try {
        return JSON.parse(authStorage().getItem(USER_KEY) ?? 'null') as Data | null;
      } catch {
        return null;
      }
    })();
    const pick = (k: string) => params.get(k) ?? '';
    const search = pick('search').trim().toLowerCase();
    const scope = pick('scope');
    const status = pick('status');
    const priority = pick('priority');
    const zone = pick('zone');
    const category = pick('category_id');
    const assignee = pick('assignee_id');
    const out = rows
      .filter((row) => (status ? row.status === status : true))
      .filter((row) => (priority ? row.priority === priority : true))
      .filter((row) => (zone ? row.zone === zone : true))
      .filter((row) => (category ? String(row.category_id) === category : true))
      .filter((row) => (assignee ? String(row.assignee_id ?? '') === assignee : true))
      .filter((row) => (scope === 'unassigned' ? !row.assignee_id : true))
      .filter((row) => (scope === 'own' ? row.assignee_id === me?.id || row.co_assignee_id === me?.id : true))
      .filter((row) => {
        if (!search) return true;
        const hay = [row.ticket_no, row.title, row.location_desc, row.resident_name, row.category_name, row.zone, row.assignee_name]
          .filter(Boolean)
          .join(' ')
          .toLowerCase();
        return hay.includes(search);
      });
    for (const row of out) await signTicket(row);
    return out as T;
  }

  const ticket = /^\/admin\/tickets\/([^/]+)(?:\/(.+))?$/.exec(route);
  if (ticket) {
    const ticketId = id(ticket[1]);
    const action = ticket[2];
    if (!action) {
      if (verb === 'DELETE') {
        await rpc('admin_ticket_delete', { p_id: ticketId });
        return undefined as T;
      }
      return (await bundleOf(await rpc<Data>('ticket_bundle', { p_id: ticketId }))) as T;
    }

    if (action === 'edit') {
      return (await bundleOf(await rpc<Data>('admin_ticket_edit', { p_id: ticketId, p_payload: body ?? {} }))) as T;
    }

    const review = /^requests\/(\d+)\/(approve|reject)$/.exec(action);
    const map: Record<string, string> = {
      accept: 'accept',
      'force-accept': 'force_accept',
      support: 'support',
      request: 'request',
      assign: 'assign',
      start: 'start',
      complete: 'complete',
      reject: 'reject',
      release: 'release',
      cancel: 'cancel',
    };
    const name = review ? `${review[2]}_request` : map[action];
    if (!name) throw new ApiError('Unknown endpoint', 404);

    let payload: Data = (body as Data) ?? {};
    if (review) payload = { request_id: Number(review[1]) };
    if (action === 'complete' && body instanceof FormData) {
      const note = String(body.get('note') ?? '');
      const relay = String(body.get('relay_tasks') ?? '');
      const files = body.getAll('photos[]').filter((f): f is File => f instanceof File);
      const paths: string[] = [];
      const { data, error } = await sb.auth.getUser();
      if (error || !data.user) throw new ApiError('Sign in again before uploading photos.', 401);
      for (const file of files) {
        const path = `${data.user.id}/${crypto.randomUUID()}.jpg`;
        const { error } = await sb.storage.from('tickets').upload(path, file, { contentType: file.type || 'image/jpeg' });
        if (error) fail(error, 'Photo upload failed.');
        paths.push(path);
      }
      payload = { note, photos: paths, relay_tasks: relay ? JSON.parse(relay) : [] };
    }

    const result = await rpc<Data>('ticket_action', { p_id: ticketId, p_action: name, p_payload: payload });
    return (await bundleOf(result)) as T;
  }

  if (route === '/admin/requests') return (await rpc<Data[]>('admin_requests')) as T;

  if (route === '/admin/counts') return (await rpc<Data>('admin_counts')) as T;
  if (route === '/admin/stats') return (await rpc<Data>('admin_stats')) as T;
  if (route === '/admin/categories') {
    const catalogue = await rpc<Data>('catalogue');
    return (catalogue.categories ?? []) as T;
  }

  // ---- 员工 ----
  if (route === '/admin/staff') {
    if (verb === 'POST') return saveAccount<T>('staff', (body ?? {}) as Data);
    if (params.get('include_inactive') === '1') {
      return (await rpc<Data[]>('admin_staff', { p_include_inactive: true })) as T;
    }
    return (await rpc<Data[]>('staff_directory')) as T;
  }

  const staff = /^\/admin\/staff\/([^/]+)(?:\/(duty))?$/.exec(route);
  if (staff) {
    const staffId = id(staff[1]);
    if (staff[2] === 'duty') {
      return (await rpc<Data>('admin_duty', { p_id: staffId, p_status: (body as Data)?.duty_status })) as T;
    }
    if (verb === 'DELETE') {
      await rpc('admin_staff_delete', { p_id: staffId });
      return undefined as T;
    }
    const profile = (body ?? {}) as Data;
    if (profile.email !== undefined) return saveAccount<T>('staff', profile, staff[1]);
    return (await rpc<Data>('admin_staff_save', { p_id: staffId, p_payload: profile })) as T;
  }

  // ---- 居民 ----
  if (route === '/admin/residents') {
    if (verb === 'POST') return saveAccount<T>('resident', (body ?? {}) as Data);
    return (await rpc<Data[]>('admin_residents')) as T;
  }

  const resident = /^\/admin\/residents\/([^/]+)$/.exec(route);
  if (resident) {
    return saveAccount<T>('resident', (body ?? {}) as Data, resident[1]);
  }

  // ---- 社区 ----
  if (route === '/announcements') {
    if (verb === 'POST') {
      const payload = (body ?? {}) as Data;
      await rpc('post_create', {
        p_title: payload.title ?? null,
        p_body: payload.body ?? '',
        p_topic: 'Notice',
        p_parent: null,
      });
      return undefined as T;
    }
    return (await rpc<Data[]>('feed', { p_notice: true })) as T;
  }

  if (route === '/forum') return (await rpc<Data[]>('feed', { p_notice: false })) as T;

  if (route === '/admin/moderation') return (await rpc<Data[]>('admin_moderation')) as T;

  const reply = /^\/forum\/([^/]+)\/reply$/.exec(route);
  if (reply) {
    const payload = (body ?? {}) as Data;
    await rpc('post_create', {
      p_title: null,
      p_body: payload.body ?? '',
      p_topic: 'general',
      p_parent: id(reply[1]),
    });
    return undefined as T;
  }

  const hide = /^\/(announcements|forum)\/([^/]+)\/hide$/.exec(route);
  if (hide) {
    const payload = (body ?? {}) as Data;
    await rpc('admin_hide_post', {
      p_post: id(hide[2]),
      p_reason: payload.reason ?? null,
      p_notice: hide[1] === 'announcements',
    });
    return undefined as T;
  }

  const dismiss = /^\/admin\/moderation\/([^/]+)\/dismiss$/.exec(route);
  if (dismiss) {
    await rpc('admin_dismiss_report', { p_post: id(dismiss[1]) });
    return undefined as T;
  }

  throw new ApiError('Unknown endpoint', 404);
}

function safeJson(text: string): Data {
  try {
    return JSON.parse(text) as Data;
  } catch {
    return {};
  }
}
