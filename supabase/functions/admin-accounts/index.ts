import { createClient } from 'npm:@supabase/supabase-js@2';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

function json(status: number, body: unknown) {
  return Response.json(body, { status, headers: cors });
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response(null, { headers: cors });
  if (request.method !== 'POST') return json(405, { message: 'POST required.' });

  const authorization = request.headers.get('Authorization');
  if (!authorization?.startsWith('Bearer ')) return json(401, { message: 'Sign in again.' });

  const url = Deno.env.get('SUPABASE_URL')!;
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
  const authOptions = { persistSession: false, autoRefreshToken: false };
  const caller = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, {
    auth: authOptions,
    global: { headers: { Authorization: authorization } },
  });
  const { data: verified, error: authError } = await caller.auth.getUser(authorization.slice(7));
  if (authError || !verified.user) return json(401, { message: 'Sign in again.' });

  const { data: actor, error: profileError } = await caller.rpc('me');
  if (profileError || actor?.role !== 'admin' || actor.archived) {
    return json(403, { message: 'Administrators only.' });
  }

  const input = await request.json().catch(() => null);
  const kind = input?.kind;
  if ((kind !== 'staff' && kind !== 'resident') || !input.profile) {
    return json(400, { message: 'Choose an account type and enter the profile.' });
  }
  const { name, phone, zones, professions, archived, password } = input.profile;
  const email = typeof input.profile.email === 'string' ? input.profile.email.trim().toLowerCase() : '';
  if (!email || email.length > 254 || typeof name !== 'string' || !name.trim() || name.trim().length > 100 ||
      (phone !== undefined && (typeof phone !== 'string' || phone.length > 25))) {
    return json(400, { message: 'Check the name, email and phone number.' });
  }

  const service = createClient(url, serviceKey, { auth: authOptions });
  let userId: string = input.id;
  let previousEmail: string | undefined;
  const creating = input.id == null;
  if (creating) {
    if (typeof password !== 'string' || password.length < 8 || new TextEncoder().encode(password).length > 72) {
      return json(400, { message: 'Use a password of at least 8 characters and at most 72 bytes.' });
    }
    const { data, error } = await service.auth.admin.createUser({
      email, password, email_confirm: true,
      user_metadata: { name: name.trim(), phone },
      app_metadata: { myhanns_role: kind },
    });
    if (error || !data.user) return json(400, { message: error?.message ?? 'Could not create the login.' });
    userId = data.user.id;
  } else {
    if (typeof userId !== 'string' || !/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i.test(userId)) {
      return json(400, { message: 'Invalid account ID.' });
    }
    const { data: target, error } = await service.from('users').select('role').eq('id', userId).maybeSingle();
    if (error) return json(500, { message: 'Could not load the target account.' });
    if (target?.role !== kind) return json(404, { message: 'Account not found.' });
    const { data: current, error: lookupError } = await service.auth.admin.getUserById(userId);
    if (lookupError || !current.user) return json(404, { message: 'Login account not found.' });
    if (current.user.email !== email) {
      const { error: emailError } = await service.auth.admin.updateUserById(userId, { email });
      if (emailError) return json(400, { message: emailError.message });
      previousEmail = current.user.email;
    }
  }

  const fields = kind === 'staff' ? { name, phone, zones, professions } : { name, phone, archived };
  const procedure = kind === 'staff' ? 'admin_staff_save' : 'admin_resident_save';
  const { data, error } = await caller.rpc(procedure, { p_id: userId, p_payload: fields });
  if (!error) return json(200, data);
  if (creating) {
    const { error: cleanupError } = await service.auth.admin.deleteUser(userId);
    if (cleanupError) return json(500, { message: 'Login created, but profile setup failed. Check the account in Authentication.' });
  } else if (previousEmail) {
    const { data: current } = await service.auth.admin.getUserById(userId);
    if (current.user?.email === email) {
      const { error: rollbackError } = await service.auth.admin.updateUserById(userId, { email: previousEmail });
      if (!rollbackError) return json(400, { message: error.message });
    }
    return json(500, { message: 'Profile update failed. Verify the current login email before retrying.' });
  }
  return json(400, { message: error.message });
});
