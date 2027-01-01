import { timingSafeEqual } from 'node:crypto';
import { JWT } from 'npm:google-auth-library@10';
import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2';

type Delivery = {
  device_fid: string;
  recipient_id: string;
  inbox_id: number;
  ticket_id: number | null;
  lease_id: string;
};

type DeliveryResult = 'sent' | 'skipped' | 'retry' | 'unregistered';

function authenticated(supplied: string | null, expected: string) {
  const encode = new TextEncoder();
  const actual = encode.encode(supplied ?? '');
  const secret = encode.encode(expected);
  return actual.length === secret.length && timingSafeEqual(actual, secret);
}

async function sendDelivery(
  database: SupabaseClient,
  delivery: Delivery,
  endpoint: string,
  accessToken: string,
): Promise<DeliveryResult> {
  const lease = { p_fid: delivery.device_fid, p_lease: delivery.lease_id, p_inbox_id: delivery.inbox_id };
  let outcome: DeliveryResult = 'retry';

  try {
    const { data: displayMode, error } = await database.rpc('push_delivery_mode', lease);
    if (error) throw error;
    if (!displayMode) {
      outcome = 'skipped';
    } else {
      const data: Record<string, string> = {
        user_id: delivery.recipient_id,
        inbox_id: String(delivery.inbox_id),
      };
      if (delivery.ticket_id !== null) data.ticket_id = String(delivery.ticket_id);

      // A notification payload always collapses in FCM's Android offline queue.
      // Updated Android clients render data messages themselves.
      const androidData = displayMode === 'android_data';
      if (androidData) data.myhanns_delivery = 'android_data';
      const message = androidData
        ? { fid: delivery.device_fid, data, android: { priority: 'high' } }
        : {
            fid: delivery.device_fid,
            data,
            // Keep ticket descriptions out of background lock-screen previews.
            notification: { title: 'MyHanns', body: 'You have a new update. Open MyHanns to view it.' },
            android: { priority: 'high', notification: { tag: `myhanns-inbox-${delivery.inbox_id}` } },
          };
      const response = await fetch(endpoint, {
        method: 'POST',
        headers: { Authorization: `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
        signal: AbortSignal.timeout(7000),
        body: JSON.stringify({ message }),
      });
      if (response.ok) {
        outcome = 'sent';
      } else {
        const payload = await response.json().catch(() => null);
        if (response.status === 404 && payload?.error?.details?.some((detail: { errorCode?: string }) => detail.errorCode === 'UNREGISTERED')) {
          outcome = 'unregistered';
        } else {
          console.warn(`Firebase delivery failed with HTTP ${response.status}.`);
        }
      }
    }
  } catch {
    console.warn('Notification delivery will be retried.');
  }

  const { error } = await database.rpc('finish_push_delivery', { ...lease, p_result: outcome });
  if (error) console.warn('Could not acknowledge notification delivery. The lease will expire.');
  return outcome;
}

Deno.serve(async request => {
  if (request.method !== 'POST') return new Response(null, { status: 405 });
  const secret = Deno.env.get('MYHANNS_PUSH_SECRET');
  if (!secret) return Response.json({ error: 'Dispatcher is not configured.' }, { status: 503 });
  if (!authenticated(request.headers.get('X-MyHanns-Push-Secret'), secret)) {
    return new Response(null, { status: 401 });
  }

  try {
    const credentials = JSON.parse(Deno.env.get('FIREBASE_SERVICE_ACCOUNT_JSON') ?? '{}');
    const url = Deno.env.get('SUPABASE_URL');
    const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
    if (!url || !serviceKey || typeof credentials.client_email !== 'string' ||
        typeof credentials.private_key !== 'string' || typeof credentials.project_id !== 'string') {
      return Response.json({ error: 'Dispatcher is not configured.' }, { status: 503 });
    }

    const client = new JWT({ email: credentials.client_email, key: credentials.private_key,
      scopes: ['https://www.googleapis.com/auth/firebase.messaging'] });
    const { token } = await client.getAccessToken();
    if (!token) throw new Error('Firebase credentials did not issue an access token');

    const database = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const endpoint = `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(credentials.project_id)}/messages:send`;
    const results = { sent: 0, skipped: 0, retry: 0, unregistered: 0 };
    for (let round = 0; round < 3; round++) {
      const { data, error } = await database.rpc('claim_push_deliveries', { p_limit: 12 });
      if (error) throw error;
      const batch: Delivery[] = data ?? [];
      if (batch.length === 0) break;
      const outcomes = await Promise.all(batch.map(row => sendDelivery(database, row, endpoint, token)));
      for (const outcome of outcomes) results[outcome]++;
    }
    return Response.json(results);
  } catch {
    console.error('Push dispatcher could not start or claim the next batch.');
    return Response.json({ error: 'Notification delivery unavailable.' }, { status: 503 });
  }
});
