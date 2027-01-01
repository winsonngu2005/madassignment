-- Read the latest inbox items and the full unread count from one snapshot.
create or replace function public.inbox_summary()
returns jsonb
language sql
stable
set search_path = public, pg_temp
as $$
    select jsonb_build_object(
        'alerts', (
            select coalesce(jsonb_agg(to_jsonb(recent) order by recent.id desc), '[]'::jsonb)
            from (
                select id, message, ticket_id, seen, created_at
                from public.inbox where user_id = auth.uid()
                order by id desc limit 100
            ) recent
        ),
        'unread_count', (
            select count(*) from public.inbox where user_id = auth.uid() and not seen
        )
    )
$$;

create or replace function public.mark_inbox_seen(p_id bigint)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    actor public.users := public.me();
begin
    update public.inbox set seen = true where id = p_id and user_id = actor.id and not seen;
    if found then perform public.bump_signal(); end if;
end
$$;

-- A client that lost its response can recover the original report before
-- touching local photos or uploading them again.
create or replace function public.submitted_report(p_nonce text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
    actor public.users := public.me();
begin
    if actor.role <> 'resident' then
        raise exception 'Only residents can recover a submission' using errcode = '42501';
    end if;
    return (
        select public.ticket_bundle(ticket_id) from public.submissions
         where user_id = actor.id and nonce = p_nonce
    );
end
$$;

revoke execute on function public.inbox_summary(), public.mark_inbox_seen(bigint), public.submitted_report(text)
    from public, anon;
grant execute on function public.inbox_summary(), public.mark_inbox_seen(bigint), public.submitted_report(text)
    to authenticated;

do $$
begin
    if to_regprocedure('public.ticket_action_before_deadline_fix(bigint,text,jsonb)') is null then
        alter function public.ticket_action(bigint, text, jsonb) rename to ticket_action_before_deadline_fix;
    end if;
end
$$;

revoke execute on function public.ticket_action_before_deadline_fix(bigint, text, jsonb)
    from public, anon, authenticated;

create or replace function public.ticket_action(p_id bigint, p_action text, p_payload jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    saved_due jsonb;
    accepted jsonb;
begin
    if p_action is distinct from 'accept' then
        return public.ticket_action_before_deadline_fix(p_id, p_action, p_payload);
    end if;

    -- Read the latest saved deadline under the same lock as acceptance.
    select nullif(ticket.details -> 'due_at', 'null'::jsonb) into saved_due
      from public.tickets ticket
     where ticket.id = p_id and public.can_see_ticket(ticket)
     for update;

    accepted := public.ticket_action_before_deadline_fix(p_id, p_action, p_payload);
    if saved_due is null then
        return accepted;
    end if;

    update public.tickets
       set details = jsonb_set(details, '{due_at}', saved_due)
     where id = p_id;
    return public.ticket_bundle(p_id);
end
$$;

revoke execute on function public.ticket_action(bigint, text, jsonb) from public, anon;
grant execute on function public.ticket_action(bigint, text, jsonb) to authenticated;

notify pgrst, 'reload schema';
