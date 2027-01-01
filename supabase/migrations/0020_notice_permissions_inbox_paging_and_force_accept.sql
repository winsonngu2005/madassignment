-- Apply the same announcement permission to the publishing RPC and table writes.
create or replace function public.require_notice_admin()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
    if (new.topic = 'Notice' or (tg_op = 'UPDATE' and old.topic = 'Notice'))
       and auth.uid() is not null and not public.is_admin() then
        raise exception 'Only administrators can publish or edit announcements' using errcode = '42501';
    end if;
    return new;
end
$$;

revoke execute on function public.require_notice_admin() from public, anon, authenticated;

drop trigger if exists require_notice_admin on public.posts;
create trigger require_notice_admin before insert or update on public.posts
    for each row execute function public.require_notice_admin();

-- A cursor by notification ID stays valid when newer messages arrive.
create or replace function public.inbox_page(p_before_id bigint default null)
returns jsonb
language sql
stable
set search_path = public, pg_temp
as $$
    with page as (
        select id, message, ticket_id, seen, created_at
          from public.inbox
         where user_id = auth.uid() and (p_before_id is null or id < p_before_id)
         order by id desc limit 101
    )
    select jsonb_build_object(
        'alerts', (
            select coalesce(jsonb_agg(to_jsonb(item) order by item.id desc), '[]'::jsonb)
              from (select * from page order by id desc limit 100) item
        ),
        'has_more', (select count(*) > 100 from page)
    )
$$;

create or replace function public.inbox_summary()
returns jsonb
language sql
stable
set search_path = public, pg_temp
as $$
    select public.inbox_page() || jsonb_build_object(
        'unread_count', (select count(*) from public.inbox where user_id = auth.uid() and not seen)
    )
$$;

revoke execute on function public.inbox_page(bigint) from public, anon;
grant execute on function public.inbox_page(bigint) to authenticated;

create or replace function public.ticket_action(p_id bigint, p_action text, p_payload jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    saved_due jsonb;
    default_due timestamptz;
    accepted jsonb;
begin
    if p_action is null or p_action not in ('accept', 'force_accept') then
        return public.ticket_action_before_deadline_fix(p_id, p_action, p_payload);
    end if;

    -- Read the saved deadline and category SLA while the ticket is locked.
    select nullif(ticket.details -> 'due_at', 'null'::jsonb),
           now() + make_interval(hours => coalesce(
               nullif(ticket.details ->> 'sla_hours', '')::integer, category.sla_hours, 24
           ))
      into saved_due, default_due
      from public.tickets ticket
      join public.categories category on category.id = ticket.category_id
     where ticket.id = p_id and public.can_see_ticket(ticket)
     for update of ticket;

    if p_action = 'force_accept' then
        if nullif(p_payload ->> 'due_at', '') is null then
            p_payload := coalesce(p_payload, '{}'::jsonb) - 'due_at';
            if saved_due is null then
                p_payload := p_payload || jsonb_build_object('due_at', default_due);
            end if;
        end if;
        return public.ticket_action_before_deadline_fix(p_id, p_action, p_payload);
    end if;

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

notify pgrst, 'reload schema';
