-- Only database workflows may write notifications, timeline entries and revisions.
revoke execute on function public.notify_user(uuid, text, bigint),
    public.notify_others(uuid[], text, bigint),
    public.log_event(bigint, text, text, text, boolean, jsonb), public.bump_signal()
    from public, anon, authenticated;

-- Current paths start with the uploader's UUID. Keep existing paths readable
-- through the ticket's media records and allow owners to read pending uploads.
create index if not exists media_storage_path on public.media (storage_path);

drop policy if exists ticket_photos_read on storage.objects;
create policy ticket_photos_read on storage.objects
    for select to authenticated using (
        bucket_id = 'tickets' and (
            owner_id = (select auth.uid())::text or exists (
                select 1 from public.media photo
                join public.tickets ticket on ticket.id = photo.ticket_id
                where photo.storage_path = storage.objects.name
                  and not ticket.removed and public.can_see_ticket(ticket)
            )
        )
    );

drop policy if exists ticket_photos_write on storage.objects;
create policy ticket_photos_write on storage.objects
    for insert to authenticated with check (
        bucket_id = 'tickets' and (storage.foldername(name))[1] = (select auth.uid())::text
    );

create or replace function public.require_owned_ticket_photo()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    uploader uuid := auth.uid();
begin
    if uploader is not null and not exists (
        select 1 from storage.objects photo
         where photo.bucket_id = 'tickets' and photo.name = new.storage_path
           and photo.owner_id = uploader::text
    ) then
        raise exception 'Attach a photo uploaded by your account' using errcode = '42501';
    end if;
    return new;
end
$$;

drop trigger if exists require_owned_ticket_photo on public.media;
create trigger require_owned_ticket_photo before insert or update of storage_path on public.media
    for each row execute function public.require_owned_ticket_photo();

revoke execute on function public.require_owned_ticket_photo() from public, anon, authenticated;
revoke insert, update, delete on public.media from public, anon, authenticated;

do $$
begin
    if to_regprocedure('public.ticket_action_before_rework(bigint,text,jsonb)') is null then
        alter function public.ticket_action(bigint, text, jsonb) rename to ticket_action_before_rework;
    end if;
end
$$;

revoke execute on function public.ticket_action_before_rework(bigint, text, jsonb) from public, anon, authenticated;

create or replace function public.ticket_action(p_id bigint, p_action text, p_payload jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    resident public.users;
    ticket public.tickets;
    worker public.users;
    task_list jsonb;
    next_task_id bigint;
    next_sequence integer;
    next_status public.ticket_status;
    reason text;
begin
    if p_action is distinct from 'rework' then
        return public.ticket_action_before_rework(p_id, p_action, p_payload);
    end if;

    resident := public.me();
    if resident.role <> 'resident' or resident.archived then
        raise exception 'Only the resident can request rework' using errcode = '42501';
    end if;
    select * into ticket from public.tickets where id = p_id and not removed for update;
    if not found or ticket.resident_id is distinct from resident.id then
        raise exception 'Report unavailable' using errcode = 'P0002';
    end if;
    if p_payload ? 'version' and (p_payload ->> 'version')::integer is distinct from ticket.version then
        raise exception 'Ticket changed. Refresh and retry.' using errcode = '40001';
    end if;
    if ticket.status <> 'completed' or ticket.details ->> 'acceptance_status' is distinct from 'awaiting_acceptance'
       or coalesce(ticket.review_due, (ticket.details ->> 'acceptance_due_at')::timestamptz, '-infinity'::timestamptz) <= now() then
        raise exception 'Review period closed' using errcode = '23505';
    end if;
    reason := nullif(left(btrim(p_payload ->> 'note'), 500), '');
    if reason is null then raise exception 'Tell us what needs rework' using errcode = '22023'; end if;

    select * into worker from public.users
     where id = ticket.assignee_id and role = 'staff' and not archived and duty_status = 'on_duty';
    next_status := case when worker.id is null then 'pending'::public.ticket_status else 'accepted'::public.ticket_status end;
    task_list := coalesce(nullif(ticket.details -> 'work_tasks', 'null'::jsonb), '[]'::jsonb);
    select coalesce(max((task ->> 'id')::bigint), 0) + 1, coalesce(max((task ->> 'sequence_no')::integer), 0) + 1
      into next_task_id, next_sequence from jsonb_array_elements(task_list) task;
    task_list := task_list || jsonb_build_array(jsonb_build_object(
        'id', next_task_id, 'sequence_no', next_sequence,
        'task_code', coalesce(ticket.details ->> 'category_code', 'rework'), 'task_label', 'Rework',
        'task_status', case when worker.id is null then 'queued' else 'ready' end,
        'assignee_id', worker.id, 'assignee_name', worker.name
    ));

    update public.tickets set status = next_status, assignee_id = worker.id, co_assignee_id = null,
        review_due = null, version = version + 1,
        details = ticket.details || jsonb_build_object(
            'work_tasks', task_list, 'rework_reason', reason, 'acceptance_status', 'rework',
            'acceptance_due_at', null, 'completed_at', null, 'confirmed_at', null,
            'assignee_id', worker.id, 'assignee_name', worker.name, 'co_assignee_id', null, 'co_assignee_name', null,
            'offered_staff_ids', '[]'::jsonb, 'is_public', false, 'auto_assigned', false,
            'due_at', case when worker.id is not null then now() + make_interval(hours => coalesce((ticket.details ->> 'sla_hours')::integer, 24)) end,
            'admin_attention', worker.id is null,
            'admin_attention_reason', case when worker.id is null then 'Assign an on-duty worker for rework.' end
        ) where id = p_id;

    if worker.id is not null then perform public.notify_user(worker.id, ticket.ticket_no || ' · rework requested', p_id); end if;
    perform public.log_event(p_id, 'completed', next_status::text, reason);
    perform public.bump_signal();
    return public.ticket_bundle(p_id);
end
$$;

revoke execute on function public.ticket_action(bigint, text, jsonb) from public, anon;
grant execute on function public.ticket_action(bigint, text, jsonb) to authenticated;

-- Earlier versions could leave a rework ticket with only completed tasks.
with stranded as (
    select ticket.id, ticket.status, ticket.assignee_id, ticket.details, tasks.items,
        worker.name as assignee_name, counters.next_id, counters.next_position
      from public.tickets ticket
      left join public.users worker on worker.id = ticket.assignee_id
      cross join lateral (select coalesce(nullif(ticket.details -> 'work_tasks', 'null'::jsonb), '[]'::jsonb) as items) tasks
      cross join lateral (
          select coalesce(max((task ->> 'id')::bigint), 0) + 1 as next_id,
                 coalesce(max((task ->> 'sequence_no')::integer), 0) + 1 as next_position
            from jsonb_array_elements(tasks.items) task
      ) counters
     where not ticket.removed and ticket.status in ('accepted', 'pending') and ticket.details ->> 'acceptance_status' = 'rework'
       and not exists (select 1 from jsonb_array_elements(tasks.items) task
                        where task ->> 'task_status' in ('ready', 'queued', 'in_progress', 'blocked'))
)
update public.tickets ticket set version = ticket.version + 1,
    details = ticket.details || jsonb_build_object('work_tasks', stranded.items || jsonb_build_array(jsonb_build_object(
        'id', stranded.next_id, 'sequence_no', stranded.next_position, 'task_label', 'Rework',
        'task_code', coalesce(stranded.details ->> 'category_code', 'rework'),
        'task_status', case when stranded.status = 'accepted' then 'ready' else 'queued' end,
        'assignee_id', case when stranded.status = 'accepted' then stranded.assignee_id end,
        'assignee_name', case when stranded.status = 'accepted' then stranded.assignee_name end
    ))) from stranded where ticket.id = stranded.id;

select public.bump_signal();
