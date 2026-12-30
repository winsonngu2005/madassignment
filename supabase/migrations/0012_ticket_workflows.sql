-- Staff requests are stored on the ticket and reviewed under the same row lock.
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
            if nullif(p_payload ->> 'new_due_at', '')::timestamptz is null then
                raise exception 'Choose a new target completion time' using errcode = '22023';
            end if;
            item := item || jsonb_build_object('new_due_at', (p_payload ->> 'new_due_at')::timestamptz);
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
                    ticket_details := ticket_details || jsonb_build_object('due_at', (item ->> 'new_due_at')::timestamptz);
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

create or replace function public.ticket_finish_or_handoff(p_id bigint, p_action text, p_payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    actor public.users := public.me();
    ticket public.tickets;
    previous_bundle jsonb;
    next_status public.ticket_status := 'in_progress';
    tasks jsonb;
    task jsonb;
    active_index integer;
    next_index integer;
    next_id integer;
    handoffs integer;
    relay text;
    photos jsonb := '[]'::jsonb;
    worker public.users;
    note text := nullif(btrim(p_payload ->> 'note'), '');
    attention text;
begin
    select * into ticket from public.tickets where id = p_id and not removed for update;
    if ticket.id is null or public.can_see_ticket(ticket) is not true then
        raise exception 'Report unavailable' using errcode = 'P0002';
    end if;
    if actor.archived or actor.role <> 'staff' or (actor.id is distinct from ticket.assignee_id
        and (p_action = 'support' or actor.id is distinct from ticket.co_assignee_id)) then
        raise exception 'Only assigned staff can do this' using errcode = '42501';
    end if;
    if ticket.status <> 'in_progress' then raise exception 'Start work first' using errcode = '23505'; end if;
    if p_payload ? 'version' and (p_payload ->> 'version')::integer <> ticket.version then
        raise exception 'Ticket changed. Refresh and retry.' using errcode = '40001';
    end if;
    previous_bundle := public.ticket_bundle(p_id);
    tasks := coalesce(ticket.details -> 'work_tasks', '[]'::jsonb);
    handoffs := coalesce((ticket.details ->> 'handoff_count')::integer, 0);
    select coalesce(max((t ->> 'id')::integer), 0) + 1 into next_id from jsonb_array_elements(tasks) t;
    select (t.ordinality - 1)::integer, t.value into active_index, task
      from jsonb_array_elements(tasks) with ordinality t where t.value ->> 'task_status' = 'in_progress' limit 1;
    if active_index is null then
        raise exception 'There is no active work task' using errcode = '23505';
    end if;

    if p_action = 'support' then
        note := nullif(btrim(p_payload ->> 'reason'), '');
        if note is null then raise exception 'Explain what support is needed' using errcode = '22023'; end if;
        select * into worker from public.users where id = (p_payload ->> 'helper_id')::uuid
            and role = 'staff' and not archived and duty_status = 'on_duty' and id <> actor.id
            and zones ? (ticket.details ->> 'zone');
        if worker.id is null then raise exception 'Choose an available colleague in this zone' using errcode = '22023'; end if;
        tasks := jsonb_set(tasks, array[active_index::text], task ||
            jsonb_build_object('task_status', 'blocked', 'blocked_by_task_id', next_id));
        tasks := tasks || jsonb_build_array(jsonb_build_object('id', next_id,
            'task_code', coalesce(worker.professions ->> 0, 'support'), 'task_label', worker.name || ' prerequisite support',
            'sequence_no', task -> 'sequence_no', 'task_status', 'in_progress',
            'assignee_id', worker.id, 'assignee_name', worker.name));
        handoffs := handoffs + 1;
        note := 'Support assigned to ' || worker.name || ': ' || note;
    else
        photos := coalesce(p_payload -> 'photos', '[]'::jsonb);
        if jsonb_typeof(photos) <> 'array' or jsonb_array_length(photos) not between 1 and 3 then
            raise exception 'Attach one to three completion photos' using errcode = '22023';
        end if;
        insert into public.media (ticket_id, storage_path) select p_id, value from jsonb_array_elements_text(photos);
        tasks := jsonb_set(tasks, array[active_index::text, 'task_status'], '"completed"');
        note := coalesce(note, 'Work completed');

        select (t.ordinality - 1)::integer into next_index from jsonb_array_elements(tasks) with ordinality t
         where t.value ->> 'task_status' = 'blocked' and t.value ->> 'blocked_by_task_id' = task ->> 'id' limit 1;
        if next_index is not null then
            select * into worker from public.users where id = (tasks -> next_index ->> 'assignee_id')::uuid
                and role = 'staff' and not archived and duty_status = 'on_duty';
            tasks := jsonb_set(tasks, array[next_index::text, 'blocked_by_task_id'], 'null');
        else
            for relay in select value from jsonb_array_elements_text(coalesce(p_payload -> 'relay_tasks', '[]'::jsonb)) loop
                if relay not in ('cleaner', 'masonry_odd_job') then
                    raise exception 'Unknown relay job' using errcode = '22023';
                end if;
                tasks := tasks || jsonb_build_array(jsonb_build_object('id', next_id, 'task_code', relay,
                    'task_label', case when relay = 'cleaner' then 'Cleaning / mopping' else 'Masonry / odd-job' end,
                    'sequence_no', next_id, 'task_status', 'queued'));
                next_id := next_id + 1;
                handoffs := handoffs + 1;
            end loop;
            select (t.ordinality - 1)::integer into next_index from jsonb_array_elements(tasks) with ordinality t
             where t.value ->> 'task_status' in ('queued', 'ready') order by (t.value ->> 'sequence_no')::integer limit 1;
            if next_index is not null then
                select * into worker from public.users
                 where id = (public.candidates(ticket.details ->> 'zone', tasks -> next_index ->> 'task_code'))[1];
            end if;
        end if;

        if next_index is null then
            next_status := 'completed';
            ticket.review_due := now() + interval '48 hours';
            ticket.details := ticket.details || jsonb_build_object('completed_at', now(),
                'acceptance_status', 'awaiting_acceptance', 'acceptance_due_at', ticket.review_due);
            -- Keep the last assignee for resident rework and the work history.
            worker.id := ticket.assignee_id;
            worker.name := ticket.details ->> 'assignee_name';
        else
            if worker.id is null then
                next_status := 'pending';
                attention := 'No on-duty worker is available for the next task.';
            end if;
            tasks := jsonb_set(tasks, array[next_index::text], (tasks -> next_index) || jsonb_build_object(
                'task_status', case when worker.id is null then 'queued' else 'in_progress' end,
                'assignee_id', worker.id, 'assignee_name', worker.name));
        end if;
    end if;

    if handoffs > 3 and attention is null and next_status <> 'completed' then
        attention := 'More than three staff handoffs; admin coordination required.';
    end if;
    ticket.details := ticket.details || jsonb_build_object('work_tasks', tasks, 'handoff_count', handoffs,
        'assignee_id', worker.id, 'assignee_name', worker.name, 'admin_attention', attention is not null,
        'admin_attention_reason', attention, 'is_public', false, 'offered_staff_ids', '[]'::jsonb);
    if next_status <> 'completed' then
        ticket.details := ticket.details || jsonb_build_object('co_assignee_id', null, 'co_assignee_name', null);
        ticket.co_assignee_id := null;
    end if;
    update public.tickets set status = next_status, assignee_id = worker.id, co_assignee_id = ticket.co_assignee_id,
        details = ticket.details, review_due = ticket.review_due, version = version + 1
     where id = p_id returning * into ticket;
    perform public.log_event(p_id, 'in_progress', next_status::text, note, false, jsonb_build_object('photo_urls', photos));
    if worker.id is not null and worker.id <> actor.id and next_status <> 'completed' then
        perform public.notify_user(worker.id, ticket.ticket_no || ' · next task assigned', p_id);
    end if;
    perform public.notify_user(ticket.resident_id, ticket.ticket_no || ' · ' || next_status::text, p_id);
    perform public.bump_signal();
    if public.can_see_ticket(ticket) then return public.ticket_bundle(p_id); end if;
    return previous_bundle || jsonb_build_object('ticket', public.ticket_json(ticket));
end
$$;

revoke execute on function public.ticket_finish_or_handoff(bigint, text, jsonb) from public, anon, authenticated;

-- Keep the existing status transitions for actions that already work.
do $$
begin
    if to_regprocedure('public.ticket_action_before_workflow_update(bigint,text,jsonb)') is null then
        alter function public.ticket_action(bigint, text, jsonb) rename to ticket_action_before_workflow_update;
    end if;
end
$$;

revoke execute on function public.ticket_action_before_workflow_update(bigint, text, jsonb) from public, anon, authenticated;

create or replace function public.ticket_action(p_id bigint, p_action text, p_payload jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    actor public.users := public.me();
    ticket public.tickets;
    tasks jsonb;
    item jsonb;
    task_index integer;
    worker_name text;
    review_requests jsonb;
begin
    if actor.archived then raise exception 'Account unavailable' using errcode = '42501'; end if;
    if p_action in ('request', 'approve_request', 'reject_request') then
        return public.ticket_review_request(p_id, p_action, p_payload);
    elsif p_action in ('complete', 'support') then
        return public.ticket_finish_or_handoff(p_id, p_action, p_payload);
    end if;

    if p_action in ('assign', 'reassign', 'force_accept') then
        if actor.role <> 'admin' then raise exception 'Administrators only' using errcode = '42501'; end if;
        select * into ticket from public.tickets where id = p_id and not removed for update;
        if ticket.id is null then raise exception 'Report unavailable' using errcode = 'P0002'; end if;
        if p_action = 'force_accept' then
            if ticket.status <> 'pending' or ticket.assignee_id is null then
                raise exception 'Assign a staff member to the pending ticket first' using errcode = '23505';
            end if;
            p_payload := p_payload || jsonb_build_object('assignee_id', ticket.assignee_id);
        end if;
        if p_payload ? 'priority' and coalesce(p_payload ->> 'priority', '') not in ('low', 'normal', 'urgent') then
            raise exception 'Invalid priority' using errcode = '22023';
        end if;
        perform public.ticket_action_before_workflow_update(p_id, 'assign', p_payload);
        select * into ticket from public.tickets where id = p_id;
        worker_name := ticket.details ->> 'assignee_name';
        tasks := coalesce(ticket.details -> 'work_tasks', '[]'::jsonb);
        select t.value, (t.ordinality - 1)::integer into item, task_index
          from jsonb_array_elements(tasks) with ordinality t
         where t.value ->> 'task_status' in ('queued', 'ready', 'in_progress')
         order by (t.value ->> 'sequence_no')::integer limit 1;
        if task_index is not null then
            tasks := jsonb_set(tasks, array[task_index::text], item || jsonb_build_object(
                'task_status', 'ready', 'assignee_id', ticket.assignee_id, 'assignee_name', worker_name));
        end if;
        ticket.details := ticket.details || jsonb_build_object('work_tasks', tasks, 'auto_assigned', false,
            'admin_attention', false, 'admin_attention_reason', null);
        if p_payload ? 'due_at' then
            ticket.details := ticket.details || jsonb_build_object('due_at', (p_payload ->> 'due_at')::timestamptz);
        end if;
        if p_payload ? 'priority' then
            ticket.details := ticket.details || jsonb_build_object('priority', p_payload ->> 'priority');
        end if;
        if p_action = 'force_accept' then
            select coalesce(jsonb_agg(case when r.value ->> 'type' = 'reject_review' and r.value ->> 'status' = 'pending'
                then r.value || jsonb_build_object('status', 'rejected') else r.value end order by r.ordinality), '[]'::jsonb)
              into review_requests from jsonb_array_elements(coalesce(ticket.details -> 'requests', '[]'::jsonb)) with ordinality r;
            ticket.details := ticket.details || jsonb_build_object('requests', review_requests);
        end if;
        update public.tickets set details = ticket.details where id = p_id;
        perform public.notify_user(ticket.assignee_id, ticket.ticket_no || ' · assigned to you', p_id);
        return public.ticket_bundle(p_id);
    end if;

    if p_action in ('reject', 'cancel') and p_payload ? 'reason' then
        p_payload := p_payload || jsonb_build_object('note', p_payload ->> 'reason');
    end if;
    if p_action = 'cancel' and actor.role = 'staff' then
        raise exception 'Submit a cancellation request for administrator review' using errcode = '42501';
    end if;
    return public.ticket_action_before_workflow_update(p_id, p_action, p_payload);
end
$$;

revoke execute on function public.ticket_action(bigint, text, jsonb) from public, anon;
grant execute on function public.ticket_action(bigint, text, jsonb) to authenticated;

create or replace function public.auto_confirm_completed_tickets()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    ticket public.tickets;
    confirmed integer := 0;
begin
    for ticket in select * from public.tickets where status = 'completed' and not removed
        and review_due <= now() and details ->> 'acceptance_status' = 'awaiting_acceptance'
        order by review_due, id limit 200 for update skip locked
    loop
        update public.tickets set review_due = null, version = version + 1,
            details = ticket.details || jsonb_build_object('acceptance_status', 'accepted', 'confirmed_at', now())
         where id = ticket.id;
        perform public.log_event(ticket.id, 'completed', 'completed', 'Repair automatically confirmed after 48 hours.');
        perform public.notify_user(ticket.resident_id, ticket.ticket_no || ' · repair automatically confirmed', ticket.id);
        confirmed := confirmed + 1;
    end loop;
    if confirmed > 0 then perform public.bump_signal(); end if;
    return confirmed;
end
$$;

revoke execute on function public.auto_confirm_completed_tickets() from public, anon, authenticated;

create extension if not exists pg_cron;
select cron.schedule('myhanns-auto-confirm-tickets', '* * * * *', 'select public.auto_confirm_completed_tickets();');
