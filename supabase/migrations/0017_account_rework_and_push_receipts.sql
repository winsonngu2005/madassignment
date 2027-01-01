-- Archived users must be blocked by the database even if an Auth session remains.
create or replace function public.me()
returns public.users
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
    profile public.users;
begin
    if auth.uid() is null then raise exception 'Not signed in' using errcode = '28000'; end if;
    select * into profile from public.users where id = auth.uid();
    if not found then raise exception 'Profile missing for this account' using errcode = '28000'; end if;
    if profile.archived then raise exception 'This account has been deactivated' using errcode = '28000'; end if;
    return profile;
end
$$;

create or replace function public.app_role()
returns public.user_role
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select role from public.users where id = auth.uid() and not archived
$$;

-- Apply the same check to direct requests that do not pass through an RPC.
drop policy if exists tickets_active_account on public.tickets;
create policy tickets_active_account on public.tickets as restrictive for all to authenticated
    using (public.app_role() is not null) with check (public.app_role() is not null);

drop policy if exists inbox_active_account on public.inbox;
create policy inbox_active_account on public.inbox as restrictive for all to authenticated
    using (public.app_role() is not null) with check (public.app_role() is not null);

drop policy if exists ticket_photos_active_account on storage.objects;
create policy ticket_photos_active_account on storage.objects as restrictive for all to authenticated
    using (bucket_id <> 'tickets' or public.app_role() is not null)
    with check (bucket_id <> 'tickets' or public.app_role() is not null);

-- The legacy rework flow could mark a ticket pending but leave its former
-- assignee in both the ticket row and the details used by the admin queue.
update public.tickets
   set assignee_id = null, co_assignee_id = null, version = version + 1,
       details = details || jsonb_build_object(
           'assignee_id', null, 'assignee_name', null, 'co_assignee_id', null, 'co_assignee_name', null,
           'auto_assigned', false, 'manual_pool', false, 'is_public', false, 'offered_staff_ids', '[]'::jsonb,
           'admin_attention_reason', 'Assign an on-duty worker for rework.'
       )
 where not removed and status = 'pending' and details ->> 'acceptance_status' = 'rework'
   and details @> '{"admin_attention":true}'::jsonb
   and (assignee_id is not null or co_assignee_id is not null or details ->> 'assignee_id' is not null
        or details ->> 'co_assignee_id' is not null or details @> '{"is_public":true}'::jsonb
        or coalesce(nullif(details -> 'offered_staff_ids', 'null'::jsonb), '[]'::jsonb) <> '[]'::jsonb);

select public.bump_signal();

-- The pending-ticket editor is also used by the Unassigned list. Rework must
-- go through assignment so the queued task becomes ready for the new worker.
create or replace function public.admin_ticket_edit(p_id bigint, p_payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    actor public.users := public.me();
    ticket public.tickets;
    changed_details jsonb;
begin
    if actor.role <> 'admin' then raise exception 'Administrators only' using errcode = '42501'; end if;
    select * into ticket from public.tickets where id = p_id and not removed for update;
    if not found then raise exception 'Report unavailable' using errcode = 'P0002'; end if;

    if ticket.status = 'pending' and ticket.details ->> 'acceptance_status' = 'rework'
       and nullif(p_payload ->> 'assignee_id', '') is not null then
        return public.ticket_action(p_id, 'assign', p_payload);
    end if;

    changed_details := coalesce(ticket.details, '{}'::jsonb);
    if p_payload ? 'priority' then
        changed_details := changed_details || jsonb_build_object('priority', p_payload ->> 'priority');
    end if;
    if p_payload ? 'due_at' then
        changed_details := changed_details || jsonb_build_object('due_at', p_payload -> 'due_at');
    end if;
    if p_payload ? 'assignee_id' then
        changed_details := changed_details || jsonb_build_object('assignee_id', p_payload -> 'assignee_id');
    end if;

    update public.tickets set details = changed_details, version = version + 1 where id = p_id;
    perform public.log_event(p_id, ticket.status::text, ticket.status::text,
        coalesce(nullif(p_payload ->> 'note', ''), 'Edited by administrator'));
    perform public.bump_signal();
    return public.ticket_bundle(p_id);
end
$$;

-- Sequence numbers identify messages. They do not indicate commit order.
create table if not exists public.push_delivery_receipts (
    fid varchar(255) not null references public.push_devices(fid) on delete cascade,
    inbox_id bigint not null references public.inbox(id) on delete cascade,
    primary key (fid, inbox_id)
);
create index if not exists push_delivery_receipts_inbox on public.push_delivery_receipts (inbox_id);
alter table public.push_delivery_receipts enable row level security;
revoke all on public.push_delivery_receipts from public, anon, authenticated;

-- Adopt the visible messages already covered by the old delivery cursor.
-- Clear the legacy cursor so reapplying this migration cannot skip new messages.
do $$
begin
    lock table public.push_devices in share row exclusive mode;
    insert into public.push_delivery_receipts (fid, inbox_id)
    select device.fid, notice.id
      from public.push_devices device
      join public.inbox notice on notice.user_id = device.user_id and notice.id <= device.last_inbox_id
     where device.last_inbox_id > 0
    on conflict do nothing;
    update public.push_devices set last_inbox_id = 0 where last_inbox_id > 0;
end
$$;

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
    previous_owner uuid;
    enrolled boolean := false;
begin
    if installation is null or length(installation) > 255 then
        raise exception 'Invalid Firebase installation' using errcode = '22023';
    end if;
    if not actor.alerts then raise exception 'Notifications are disabled for this account' using errcode = '42501'; end if;
    if session_id is null then raise exception 'Sign in again' using errcode = '28000'; end if;

    -- Serialize claims, reassignments and acknowledgements for this device.
    loop
        select user_id into previous_owner from public.push_devices where fid = installation for update;
        exit when found;
        insert into public.push_devices (fid, user_id, auth_session_id)
        values (installation, actor.id, session_id) on conflict (fid) do nothing;
        if found then
            enrolled := true;
            exit;
        end if;
    end loop;

    if not enrolled then
        update public.push_devices set user_id = actor.id, auth_session_id = session_id,
            retry_after = null, delivery_lease = null, delivery_lease_until = null
         where fid = installation and (user_id is distinct from actor.id or auth_session_id is distinct from session_id);
        if previous_owner is distinct from actor.id then
            delete from public.push_delivery_receipts where fid = installation;
            enrolled := true;
        end if;
    end if;

    if enrolled then
        -- Skip the existing inbox snapshot, without using its highest ID as a cutoff.
        insert into public.push_delivery_receipts (fid, inbox_id)
        select installation, id from public.inbox where user_id = actor.id
        on conflict do nothing;
    end if;
end
$$;

create or replace function public.next_push_notice(p_fid text, p_user uuid)
returns table(id bigint, ticket_id bigint)
language sql
stable
set search_path = public, pg_temp
as $$
    select notice.id, notice.ticket_id from public.inbox notice
     where notice.user_id = p_user and not notice.seen
       and not exists (select 1 from public.push_delivery_receipts receipt
                        where receipt.fid = p_fid and receipt.inbox_id = notice.id)
     order by notice.id limit 1
$$;

revoke execute on function public.next_push_notice(text, uuid) from public, anon, authenticated;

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
          cross join lateral public.next_push_notice(device.fid, device.user_id) notice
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
          and not exists (select 1 from public.push_delivery_receipts receipt
                          where receipt.fid = device.fid and receipt.inbox_id = notice.id)
    )
$$;

create or replace function public.finish_push_delivery(p_fid text, p_lease uuid, p_inbox_id bigint, p_result text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    recipient uuid;
begin
    if p_result is null or p_result not in ('sent', 'skipped', 'retry', 'unregistered') then
        raise exception 'Unknown push delivery result' using errcode = '22023';
    end if;

    select user_id into recipient from public.push_devices where fid = p_fid and delivery_lease = p_lease for update;
    if not found then return; end if;

    if p_result = 'unregistered' then
        delete from public.push_devices where fid = p_fid;
        return;
    end if;
    if p_result = 'sent' then
        insert into public.push_delivery_receipts (fid, inbox_id)
        select p_fid, id from public.inbox where id = p_inbox_id and user_id = recipient
        on conflict do nothing;
    end if;

    update public.push_devices set delivery_lease = null, delivery_lease_until = null,
        retry_after = case when p_result = 'retry' then now() + interval '5 minutes' end
    where fid = p_fid;
end
$$;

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
          and exists (select 1 from public.next_push_notice(device.fid, device.user_id))
    ) then return; end if;

    perform net.http_post(url := endpoint,
        headers := jsonb_build_object('Content-Type', 'application/json', 'X-MyHanns-Push-Secret', dispatcher_secret),
        body := '{}'::jsonb, timeout_milliseconds := 55000);
end
$$;

notify pgrst, 'reload schema';
