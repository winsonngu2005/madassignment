-- Bind installations to the current session and claim work with per-device leases.
alter table public.push_devices add column if not exists delivery_lease uuid;
alter table public.push_devices add column if not exists delivery_lease_until timestamptz;
alter table public.push_devices add column if not exists auth_session_id uuid references auth.sessions(id) on delete cascade;
create index if not exists push_devices_auth_session on public.push_devices (auth_session_id);

create or replace function public.push_device(p_fid text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    actor public.users := public.me();
    installation text := nullif(btrim(p_fid), '');
    session_id uuid := (auth.jwt() ->> 'session_id')::uuid;
begin
    if installation is null or length(installation) > 255 then
        raise exception 'Invalid Firebase installation' using errcode = '22023';
    end if;
    if actor.archived or not actor.alerts then
        raise exception 'Notifications are disabled for this account' using errcode = '42501';
    end if;
    if session_id is null then raise exception 'Sign in again' using errcode = '28000'; end if;

    insert into public.push_devices as device (fid, user_id, auth_session_id, last_inbox_id)
    values (installation, actor.id, session_id, coalesce((select max(id) from public.inbox where user_id = actor.id), 0))
    on conflict (fid) do update set user_id = excluded.user_id, auth_session_id = excluded.auth_session_id,
        last_inbox_id = case when device.user_id = excluded.user_id then device.last_inbox_id else excluded.last_inbox_id end,
        retry_after = null, delivery_lease = null, delivery_lease_until = null
    where device.user_id is distinct from excluded.user_id or device.auth_session_id is distinct from excluded.auth_session_id;
end
$$;

create or replace function public.unregister_push_device(p_fid text)
returns void
language sql
security definer
set search_path = public, pg_temp
as $$
    delete from public.push_devices where fid = p_fid and user_id = auth.uid()
      and (auth_session_id is null or auth_session_id = (auth.jwt() ->> 'session_id')::uuid)
$$;

revoke execute on function public.push_device(text), public.unregister_push_device(text) from public, anon;
grant execute on function public.push_device(text), public.unregister_push_device(text) to authenticated;
revoke insert, update, delete on public.push_devices from public, anon, authenticated;

create or replace function public.claim_push_deliveries(p_limit integer default 24)
returns table(device_fid text, recipient_id uuid, inbox_id bigint, ticket_id bigint, lease_id uuid)
language sql
security definer
set search_path = public, pg_temp
as $$
    with ready as (
        select device.fid, notice.id as inbox_id, notice.ticket_id
          from public.push_devices device
          join public.users recipient on recipient.id = device.user_id and recipient.alerts and not recipient.archived
          cross join lateral (
              select i.id, i.ticket_id from public.inbox i
               where i.user_id = device.user_id and i.id > device.last_inbox_id and not i.seen
               order by i.id limit 1
          ) notice
         where device.auth_session_id is not null and (device.retry_after is null or device.retry_after <= now())
           and (device.delivery_lease_until is null or device.delivery_lease_until <= now())
         order by notice.id, device.fid
         limit greatest(1, least(coalesce(p_limit, 24), 50)) for update of device skip locked
    )
    update public.push_devices device
       set delivery_lease = gen_random_uuid(), delivery_lease_until = now() + interval '2 minutes'
      from ready where device.fid = ready.fid
    returning device.fid::text, device.user_id, ready.inbox_id, ready.ticket_id, device.delivery_lease
$$;

-- Verify the user still owns the installation before sending. The lease also
-- prevents an earlier worker from acknowledging a reassigned installation.
create or replace function public.push_delivery_is_current(p_fid text, p_lease uuid, p_inbox_id bigint)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select exists (
        select 1 from public.push_devices device
        join public.users recipient on recipient.id = device.user_id and recipient.alerts and not recipient.archived
        join public.inbox notice on notice.id = p_inbox_id and notice.user_id = device.user_id and not notice.seen
        where device.fid = p_fid and device.auth_session_id is not null
          and device.delivery_lease = p_lease and device.delivery_lease_until > now()
    )
$$;

create or replace function public.finish_push_delivery(p_fid text, p_lease uuid, p_inbox_id bigint, p_result text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
    if p_result = 'unregistered' then
        delete from public.push_devices where fid = p_fid and delivery_lease = p_lease;
    elsif p_result in ('sent', 'skipped', 'retry') then
        update public.push_devices set delivery_lease = null, delivery_lease_until = null,
            last_inbox_id = case when p_result = 'sent' then greatest(last_inbox_id, p_inbox_id) else last_inbox_id end,
            retry_after = case when p_result = 'retry' then now() + interval '5 minutes' end
        where fid = p_fid and delivery_lease = p_lease;
    else
        raise exception 'Unknown push delivery result' using errcode = '22023';
    end if;
end
$$;

revoke execute on function public.claim_push_deliveries(integer), public.push_delivery_is_current(text, uuid, bigint),
    public.finish_push_delivery(text, uuid, bigint, text) from public, anon, authenticated;
grant execute on function public.claim_push_deliveries(integer), public.push_delivery_is_current(text, uuid, bigint),
    public.finish_push_delivery(text, uuid, bigint, text) to service_role;

-- Cron stays idle until both deployment secrets have been set in Vault.
create extension if not exists pg_net;

create or replace function public.dispatch_myhanns_push()
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    endpoint text;
    dispatcher_secret text;
begin
    select decrypted_secret into endpoint from vault.decrypted_secrets where name = 'myhanns_push_endpoint';
    select decrypted_secret into dispatcher_secret from vault.decrypted_secrets where name = 'myhanns_push_secret';
    if endpoint is null or dispatcher_secret is null then return; end if;
    if not exists (
        select 1 from public.push_devices device
        join public.users recipient on recipient.id = device.user_id and recipient.alerts and not recipient.archived
        where device.auth_session_id is not null and (device.retry_after is null or device.retry_after <= now())
          and (device.delivery_lease_until is null or device.delivery_lease_until <= now())
          and exists (select 1 from public.inbox notice
                      where notice.user_id = device.user_id and notice.id > device.last_inbox_id and not notice.seen)
    ) then return; end if;

    perform net.http_post(url := endpoint,
        headers := jsonb_build_object('Content-Type', 'application/json', 'X-MyHanns-Push-Secret', dispatcher_secret),
        body := '{}'::jsonb, timeout_milliseconds := 55000);
end
$$;

revoke execute on function public.dispatch_myhanns_push() from public, anon, authenticated;
select cron.schedule('myhanns-push-delivery', '* * * * *', 'select public.dispatch_myhanns_push();');
notify pgrst, 'reload schema';
