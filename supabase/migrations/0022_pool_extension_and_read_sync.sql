-- A public pool ticket has no assigned collaborator.
create or replace function public.clear_public_pool_collaborator()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
    new.co_assignee_id := null;
    new.details := new.details || jsonb_build_object('co_assignee_id', null, 'co_assignee_name', null);
    return new;
end
$$;

revoke execute on function public.clear_public_pool_collaborator() from public, anon, authenticated;

drop trigger if exists clear_public_pool_collaborator on public.tickets;
create trigger clear_public_pool_collaborator before update of status, assignee_id, co_assignee_id, details on public.tickets
    for each row
    when (new.status = 'pending' and new.assignee_id is null and new.co_assignee_id is not null
          and new.details ->> 'is_public' = 'true' and new.details ->> 'manual_pool' = 'true')
    execute function public.clear_public_pool_collaborator();

-- Reconcile tickets returned to the pool before the trigger was installed.
do $$
begin
    update public.tickets
       set co_assignee_id = null, version = version + 1,
           details = details || jsonb_build_object('co_assignee_id', null, 'co_assignee_name', null)
     where not removed and status = 'pending' and assignee_id is null and co_assignee_id is not null
       and details ->> 'is_public' = 'true' and details ->> 'manual_pool' = 'true';
    if found then perform public.bump_signal(); end if;
end
$$;

create or replace function public.require_later_ticket_deadline(p_proposed text, p_current text)
returns timestamptz
language plpgsql
stable
set search_path = public, pg_temp
as $$
declare
    proposed timestamptz := nullif(p_proposed, '')::timestamptz;
    current_due timestamptz := nullif(p_current, '')::timestamptz;
begin
    if proposed is null or not isfinite(proposed) or proposed <= greatest(now(), current_due) then
        raise exception 'Choose a future deadline later than the current deadline' using errcode = '22023';
    end if;
    return proposed;
end
$$;

revoke execute on function public.require_later_ticket_deadline(text, text) from public, anon, authenticated;

-- Validate extensions again at approval, with the current ticket locked.
create or replace function public.ticket_review_request(p_id bigint, p_action text, p_payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    actor public.users := public.me();
    ticket public.tickets;
    ticket_details jsonb;
    requests jsonb;
    item jsonb;
    item_index integer;
    request_id bigint;
    request_type text;
    reason text;
    note text;
    next_status public.ticket_status;
    worker public.users;
begin
    select * into ticket from public.tickets where id = p_id and not removed for update;
    if ticket.id is null or public.can_see_ticket(ticket) is not true then
        raise exception 'Report unavailable' using errcode = 'P0002';
    end if;
    if actor.archived then raise exception 'Account unavailable' using errcode = '42501'; end if;

    ticket_details := ticket.details;
    requests := coalesce(ticket_details -> 'requests', '[]'::jsonb);
    next_status := ticket.status;

    if p_action = 'request' then
        if actor.role <> 'staff' or (actor.id is distinct from ticket.assignee_id and actor.id is distinct from ticket.co_assignee_id) then
            raise exception 'Only assigned staff may submit a request' using errcode = '42501';
        end if;
        request_type := coalesce(p_payload ->> 'type', '');
        reason := nullif(left(btrim(p_payload ->> 'reason'), 500), '');
        if not ((request_type = 'reject_review' and ticket.status in ('pending', 'accepted'))
             or (request_type = 'co_worker' and ticket.status in ('accepted', 'in_progress'))
             or (request_type in ('more_time', 'reassign', 'cancel') and ticket.status = 'in_progress')) then
            raise exception 'This request is unavailable for the current ticket status' using errcode = '23505';
        end if;
        if request_type in ('reject_review', 'reassign', 'cancel') and reason is null then
            raise exception 'Enter a reason for the request' using errcode = '22023';
        end if;
        if exists (select 1 from jsonb_array_elements(requests) r
                    where r ->> 'type' = request_type and r ->> 'status' = 'pending') then
            raise exception 'There is already a pending request of this type' using errcode = '23505';
        end if;
        select coalesce(max((r ->> 'id')::bigint), 0) + 1 into request_id from jsonb_array_elements(requests) r;
        item := jsonb_build_object('id', request_id, 'type', request_type, 'status', 'pending',
            'from_staff_id', actor.id, 'from_staff_name', actor.name, 'reason', reason, 'created_at', now());
        if request_type = 'co_worker' then
            select * into worker from public.users where id = (p_payload ->> 'to_staff_id')::uuid
                and role = 'staff' and not archived and duty_status = 'on_duty' and zones ? (ticket_details ->> 'zone')
                and id <> actor.id and id is distinct from ticket.assignee_id and id is distinct from ticket.co_assignee_id;
            if worker.id is null then raise exception 'Choose an available colleague' using errcode = '22023'; end if;
            item := item || jsonb_build_object('to_staff_id', worker.id, 'to_staff_name', worker.name);
        elsif request_type = 'more_time' then
            item := item || jsonb_build_object('new_due_at', public.require_later_ticket_deadline(
                p_payload ->> 'new_due_at', ticket_details ->> 'due_at'
            ));
        end if;
        requests := requests || jsonb_build_array(item);
        note := actor.name || ' submitted a ' || replace(request_type, '_', ' ') || ' request.';
    else
        if actor.role <> 'admin' then raise exception 'Administrators only' using errcode = '42501'; end if;
        select r.value, (r.ordinality - 1)::integer into item, item_index
          from jsonb_array_elements(requests) with ordinality r
         where (r.value ->> 'id')::bigint = (p_payload ->> 'request_id')::bigint and r.value ->> 'status' = 'pending';
        if item is null then raise exception 'Request not found or already handled' using errcode = '23505'; end if;
        request_type := item ->> 'type';
        if p_action = 'approve_request' then
            if not ((request_type = 'reject_review' and ticket.status in ('pending', 'accepted'))
                 or (request_type = 'co_worker' and ticket.status in ('accepted', 'in_progress'))
                 or (request_type in ('more_time', 'reassign', 'cancel') and ticket.status = 'in_progress'))
              or ((item ->> 'from_staff_id')::uuid is distinct from ticket.assignee_id
                  and (item ->> 'from_staff_id')::uuid is distinct from ticket.co_assignee_id) then
                raise exception 'The ticket changed after this request was submitted' using errcode = '23505';
            end if;
            case request_type
                when 'co_worker' then
                    select * into worker from public.users where id = (item ->> 'to_staff_id')::uuid
                        and role = 'staff' and not archived and duty_status = 'on_duty' and zones ? (ticket_details ->> 'zone')
                        and id is distinct from ticket.assignee_id;
                    if worker.id is null then raise exception 'Colleague is no longer available' using errcode = '23505'; end if;
                    ticket.co_assignee_id := worker.id;
                    ticket_details := ticket_details || jsonb_build_object('co_assignee_id', worker.id, 'co_assignee_name', worker.name);
                    perform public.notify_user(worker.id, ticket.ticket_no || ' · assigned as co-worker', p_id);
                when 'more_time' then
                    ticket_details := ticket_details || jsonb_build_object('due_at', public.require_later_ticket_deadline(
                        item ->> 'new_due_at', ticket_details ->> 'due_at'
                    ));
                when 'reassign' then
                    next_status := 'pending';
                    ticket.assignee_id := null;
                    ticket.co_assignee_id := null;
                    ticket_details := ticket_details || jsonb_build_object('assignee_id', null, 'assignee_name', null,
                        'co_assignee_id', null, 'co_assignee_name', null, 'auto_assigned', false,
                        'is_public', false, 'offered_staff_ids', '[]'::jsonb, 'work_tasks', '[]'::jsonb);
                when 'reject_review' then
                    next_status := 'rejected';
                    ticket_details := ticket_details || jsonb_build_object('reject_reason', item ->> 'reason');
                when 'cancel' then
                    next_status := 'cancelled';
                    ticket_details := ticket_details || jsonb_build_object('cancelled_reason', item ->> 'reason', 'cancelled_at', now());
                else raise exception 'Unknown request type' using errcode = '22023';
            end case;
            item := item || jsonb_build_object('status', 'approved');
            note := 'Administrator approved the ' || replace(request_type, '_', ' ') || ' request.';
        else
            item := item || jsonb_build_object('status', 'rejected');
            note := 'Administrator declined the ' || replace(request_type, '_', ' ') || ' request.';
        end if;
        requests := jsonb_set(requests, array[item_index::text], item);
        perform public.notify_user((item ->> 'from_staff_id')::uuid, ticket.ticket_no || ' · ' || note, p_id);
    end if;

    update public.tickets set status = next_status,
        details = ticket_details || jsonb_build_object('requests', requests),
        assignee_id = ticket.assignee_id, co_assignee_id = ticket.co_assignee_id, version = version + 1
     where id = p_id;
    perform public.log_event(p_id, ticket.status::text, next_status::text, note, next_status = ticket.status);
    if next_status <> ticket.status then
        perform public.notify_user(ticket.resident_id, ticket.ticket_no || ' · ' || next_status::text, p_id);
    end if;
    perform public.bump_signal();
    return public.ticket_bundle(p_id);
end
$$;

revoke execute on function public.ticket_review_request(bigint, text, jsonb) from public, anon, authenticated;

notify pgrst, 'reload schema';
