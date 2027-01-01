-- Check that the Auth session behind an access token still exists.
create or replace function public.has_active_myhanns_session()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select exists (
        select 1 from auth.sessions
         where id = nullif(auth.jwt() ->> 'session_id', '')::uuid and user_id = auth.uid()
    )
$$;

revoke execute on function public.has_active_myhanns_session() from public, anon, authenticated;

create or replace function public.app_role()
returns public.user_role
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select role from public.users
     where id = auth.uid() and not archived and public.has_active_myhanns_session()
$$;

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
    if not public.has_active_myhanns_session() then raise exception 'Sign in again' using errcode = '28000'; end if;
    return profile;
end
$$;

-- Tickets, inbox and photos already gate access through app_role().
do $$
declare
    table_name text;
begin
    foreach table_name in array array['users', 'posts', 'reactions', 'submissions', 'push_devices'] loop
        execute format('drop policy if exists active_myhanns_account on public.%I', table_name);
        execute format(
            'create policy active_myhanns_account on public.%I as restrictive for all to authenticated
             using ((select public.app_role()) is not null) with check ((select public.app_role()) is not null)',
            table_name
        );
    end loop;
end
$$;

create or replace function public.revoke_sessions_on_archive_change()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
    -- Clearing both transitions also removes sessions opened during deactivation.
    delete from auth.sessions where user_id = new.id;
    return new;
end
$$;

revoke execute on function public.revoke_sessions_on_archive_change() from public, anon, authenticated;

drop trigger if exists revoke_sessions_on_archive_change on public.users;
create trigger revoke_sessions_on_archive_change after update of archived on public.users
    for each row when (old.archived is distinct from new.archived)
    execute function public.revoke_sessions_on_archive_change();

delete from auth.sessions session
 using public.users profile
 where session.user_id = profile.id and profile.archived;

-- Keep access to the feed scoped to active accounts. The definer can still
-- read display names without granting direct access to other profiles.
create or replace function public.feed(p_notice boolean default false)
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select coalesce(jsonb_agg(item order by ord desc), '[]'::jsonb)
      from (
        select p.id as ord,
               jsonb_build_object(
                   'id', p.id, 'title', p.title, 'body', p.body, 'topic', p.topic,
                   'author', p.author, 'parent', p.parent, 'created_at', p.created_at, 'name', u.name,
                   'likes', (select count(*) from public.reactions r where r.post_id = p.id and r.liked),
                   'liked', exists (select 1 from public.reactions r where r.post_id = p.id and r.user_id = auth.uid() and r.liked)
               ) as item
          from public.posts p
          join public.users u on u.id = p.author
         where (select public.app_role()) is not null
           and not p.hidden and (p.topic = 'Notice') = p_notice
           and (p.parent is null or exists (select 1 from public.posts root where root.id = p.parent and not root.hidden))
      ) s
$$;

create or replace function public.admin_counts()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
    actor public.users := public.me();
begin
    if actor.role <> 'admin' then raise exception 'Administrators only' using errcode = '42501'; end if;
    return jsonb_build_object(
        'unassigned', (select count(*) from public.tickets t where t.status = 'pending' and not t.removed
                        and t.assignee_id is null and coalesce((t.details -> 'offered_staff_ids')::text, '[]') = '[]'),
        'requests', (select count(*) from public.tickets t where not t.removed
                      and t.details -> 'requests' @> '[{"status":"pending"}]'::jsonb)
    );
end
$$;

-- Let the app recognize a revoked session on its usual inbox refresh.
create or replace function public.inbox_summary()
returns jsonb
language plpgsql
stable
set search_path = public, pg_temp
as $$
begin
    perform public.me();
    return public.inbox_page() || jsonb_build_object(
        'unread_count', (select count(*) from public.inbox where user_id = auth.uid() and not seen)
    );
end
$$;

-- Reassigning rework (or releasing it to the public pool) must keep past
-- tasks and put the current steps back in the assignment queue.
create or replace function public.preserve_rework_tasks()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
declare
    tasks jsonb;
    queued_task_index integer;
begin
    if new.status = 'pending' and new.assignee_id is null and new.details -> 'work_tasks' = '[]'::jsonb then
        select coalesce(jsonb_agg(
            case when task.value ->> 'task_status' in ('ready', 'in_progress') then
                task.value || jsonb_build_object('task_status', 'queued', 'assignee_id', null, 'assignee_name', null)
            else task.value end order by task.ordinality
        ), '[]'::jsonb)
          into tasks
          from jsonb_array_elements(coalesce(nullif(old.details -> 'work_tasks', 'null'::jsonb), '[]'::jsonb))
               with ordinality task;
        new.details := jsonb_set(new.details, '{work_tasks}', tasks);
        new.co_assignee_id := null;
    elsif old.status = 'pending' and new.status = 'accepted' and new.assignee_id is not null then
        tasks := coalesce(nullif(new.details -> 'work_tasks', 'null'::jsonb), '[]'::jsonb);
        if public.current_task_index(tasks) is null then
            select (task.ordinality - 1)::integer into queued_task_index
              from jsonb_array_elements(tasks) with ordinality task
             where task.value ->> 'task_status' = 'queued'
             order by (task.value ->> 'sequence_no')::integer, task.ordinality limit 1;
            if queued_task_index is not null then
                tasks := jsonb_set(tasks, array[queued_task_index::text],
                    (tasks -> queued_task_index) || jsonb_build_object('task_status', 'ready',
                      'assignee_id', new.assignee_id, 'assignee_name', new.details ->> 'assignee_name'));
                new.details := jsonb_set(new.details, '{work_tasks}', tasks);
            end if;
        end if;
    end if;
    return new;
end
$$;

revoke execute on function public.preserve_rework_tasks() from public, anon, authenticated;

drop trigger if exists preserve_rework_tasks on public.tickets;
create trigger preserve_rework_tasks before update of status, details on public.tickets
    for each row
    when (old.details ->> 'acceptance_status' = 'rework')
    execute function public.preserve_rework_tasks();

-- Create inbox items when an announcement first becomes visible. Push
-- dispatch uses the recipient's existing notification preferences.
create or replace function public.notify_announcement_published()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
    if tg_op = 'UPDATE' and old.topic = 'Notice' and not old.hidden and old.parent is null then
        return new;
    end if;
    insert into public.inbox (user_id, message)
    select id, 'Notice · ' || coalesce(nullif(btrim(new.title), ''), 'Community announcement')
      from public.users where role = 'resident' and not archived;
    return new;
end
$$;

revoke execute on function public.notify_announcement_published() from public, anon, authenticated;

drop trigger if exists notify_announcement_published on public.posts;
create trigger notify_announcement_published after insert or update of topic, hidden, parent on public.posts
    for each row when (new.topic = 'Notice' and not new.hidden and new.parent is null)
    execute function public.notify_announcement_published();

notify pgrst, 'reload schema';
