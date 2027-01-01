-- Ticket changes go through the workflow RPCs, including administrator edits.
revoke insert, update, delete on public.tickets from public, anon, authenticated;
drop policy if exists tickets_resident_insert on public.tickets;
drop policy if exists tickets_resident_update on public.tickets;
drop policy if exists tickets_staff_update on public.tickets;
drop policy if exists tickets_admin_all on public.tickets;

-- Workers use staff_directory() for coverage. Profiles are private to the
-- account holder and administrators.
drop policy if exists users_read on public.users;
create policy users_read on public.users
    for select to authenticated
    using (id = auth.uid() or public.is_admin());

create or replace function public.admin_ticket_edit(p_id bigint, p_payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    actor public.users := public.me();
    ticket public.tickets;
    worker public.users;
    changed_details jsonb;
    assignee uuid;
begin
    if actor.role <> 'admin' then raise exception 'Administrators only' using errcode = '42501'; end if;
    select * into ticket from public.tickets where id = p_id and not removed for update;
    if not found then raise exception 'Report unavailable' using errcode = 'P0002'; end if;

    assignee := ticket.assignee_id;
    changed_details := coalesce(ticket.details, '{}'::jsonb);
    if p_payload ? 'assignee_id' then
        if ticket.status <> 'pending' then
            raise exception 'Only pending tickets can be edited here' using errcode = '23505';
        end if;
        assignee := nullif(p_payload ->> 'assignee_id', '')::uuid;
        if assignee is not null then
            if ticket.details ->> 'acceptance_status' = 'rework' then
                return public.ticket_action(p_id, 'assign', p_payload);
            end if;
            select * into worker from public.users
             where id = assignee and role = 'staff' and not archived and duty_status = 'on_duty';
            if not found then
                raise exception 'Choose an available worker' using errcode = '23505';
            end if;
        end if;

        changed_details := changed_details || jsonb_build_object('assignee_id', assignee, 'assignee_name', worker.name);
        if assignee is distinct from ticket.assignee_id or assignee is null then
            changed_details := changed_details || jsonb_build_object(
                'offered_staff_ids', '[]'::jsonb, 'is_public', false, 'auto_assigned', false, 'manual_pool', false
            );
        end if;
    end if;

    if p_payload ? 'priority' then
        changed_details := changed_details || jsonb_build_object('priority', p_payload ->> 'priority');
    end if;
    if p_payload ? 'due_at' then
        changed_details := changed_details || jsonb_build_object('due_at', p_payload -> 'due_at');
    end if;

    update public.tickets set assignee_id = assignee, details = changed_details, version = version + 1 where id = p_id;
    perform public.log_event(p_id, ticket.status::text, ticket.status::text,
        coalesce(nullif(p_payload ->> 'note', ''), 'Edited by administrator'));
    perform public.bump_signal();
    return public.ticket_bundle(p_id);
end
$$;

alter table public.push_devices
    add column if not exists display_mode text not null default 'system'
    check (display_mode in ('system', 'android_data'));

-- A client opts in only when it can render Android data messages locally.
create or replace function public.push_device(p_fid text, p_display_mode text)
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
    if p_display_mode is null or p_display_mode not in ('system', 'android_data') then
        raise exception 'Unknown push display mode' using errcode = '22023';
    end if;
    if not actor.alerts then raise exception 'Notifications are disabled for this account' using errcode = '42501'; end if;
    if session_id is null then raise exception 'Sign in again' using errcode = '28000'; end if;

    -- Serialize claims, reassignments and acknowledgements for this device.
    loop
        select user_id into previous_owner from public.push_devices where fid = installation for update;
        exit when found;
        insert into public.push_devices (fid, user_id, auth_session_id, display_mode)
        values (installation, actor.id, session_id, p_display_mode) on conflict (fid) do nothing;
        if found then
            enrolled := true;
            exit;
        end if;
    end loop;

    if not enrolled then
        update public.push_devices set user_id = actor.id, auth_session_id = session_id,
            display_mode = p_display_mode, retry_after = null, delivery_lease = null, delivery_lease_until = null
         where fid = installation and (user_id is distinct from actor.id or auth_session_id is distinct from session_id);
        update public.push_devices set display_mode = p_display_mode
         where fid = installation and display_mode is distinct from p_display_mode;
        if previous_owner is distinct from actor.id then
            delete from public.push_delivery_receipts where fid = installation;
            enrolled := true;
        end if;
    end if;

    if enrolled then
        -- Skip the existing inbox snapshot without relying on sequence order.
        insert into public.push_delivery_receipts (fid, inbox_id)
        select installation, id from public.inbox where user_id = actor.id
        on conflict do nothing;
    end if;
end
$$;

-- Keep the original API for existing iOS and Android builds.
create or replace function public.push_device(p_fid text)
returns void
language sql
security definer
set search_path = public, pg_temp
as $$
    select public.push_device(p_fid, 'system')
$$;

revoke execute on function public.push_device(text), public.push_device(text, text) from public, anon;
grant execute on function public.push_device(text), public.push_device(text, text) to authenticated;

create or replace function public.push_delivery_mode(p_fid text, p_lease uuid, p_inbox_id bigint)
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select device.display_mode from public.push_devices device
     where device.fid = p_fid and public.push_delivery_is_current(p_fid, p_lease, p_inbox_id)
$$;

revoke execute on function public.push_delivery_mode(text, uuid, bigint) from public, anon, authenticated;
grant execute on function public.push_delivery_mode(text, uuid, bigint) to service_role;
