-- 0007 网页后台要用的管理接口
-- 网页原来调 PHP 的 /admin/*，这里按同样的返回形状补一层 SQL 函数。
-- 依赖 0001 到 0006。整份贴进 SQL Editor 跑一次即可，全部是 create or replace。

-- ---------- 员工 ----------
create or replace function public.admin_staff(p_include_inactive boolean default true)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
    if not public.is_admin() then
        raise exception 'Administrators only' using errcode = '42501';
    end if;

    return coalesce((
        select jsonb_agg(public.user_json(u) order by u.name)
          from public.users u
         where u.role = 'staff'
           and (p_include_inactive or u.archived = false)
    ), '[]'::jsonb);
end
$$;

-- 新建或修改员工。p_id 为空时按邮箱在 Auth 里找已有账号，
-- 找不到就报错，提示先去 Authentication 建登录账号。
create or replace function public.admin_staff_save(p_id uuid default null, p_payload jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_me public.users;
    v_email text := lower(trim(coalesce(p_payload ->> 'email', '')));
    v_row public.users;
begin
    v_me := public.me();
    if v_me.role <> 'admin' then
        raise exception 'Administrators only' using errcode = '42501';
    end if;

    if p_id is null then
        select * into v_row from public.users where email = v_email;
        if v_row.id is null then
            raise exception 'Create the login account in Supabase Authentication first, then add the staff profile'
                using errcode = '23505';
        end if;
        p_id := v_row.id;
        update public.users
           set role = 'staff',
               name = left(coalesce(nullif(trim(p_payload ->> 'name'), ''), name), 100),
               phone = left(coalesce(p_payload ->> 'phone', phone), 25),
               zones = coalesce(p_payload -> 'zones', zones),
               professions = coalesce(p_payload -> 'professions', professions),
               archived = false
         where id = p_id
        returning * into v_row;
    else
        update public.users
           set name = coalesce(nullif(trim(p_payload ->> 'name'), ''), name),
               phone = coalesce(p_payload ->> 'phone', phone),
               zones = coalesce(p_payload -> 'zones', zones),
               professions = coalesce(p_payload -> 'professions', professions),
               duty_status = coalesce((p_payload ->> 'duty_status')::public.duty_status, duty_status),
               archived = coalesce((p_payload ->> 'archived')::boolean, archived),
               email = coalesce(nullif(v_email, ''), email)
         where id = p_id
        returning * into v_row;

        if v_row.id is null then
            raise exception 'Staff not found' using errcode = 'P0002';
        end if;
    end if;

    perform public.bump_signal();
    return public.user_json(v_row);
end
$$;

create or replace function public.admin_staff_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_me public.users;
begin
    v_me := public.me();
    if v_me.role <> 'admin' then
        raise exception 'Administrators only' using errcode = '42501';
    end if;

    update public.users set archived = true where id = p_id and role = 'staff';
    if not found then
        raise exception 'Staff not found' using errcode = 'P0002';
    end if;

    perform public.bump_signal();
end
$$;

create or replace function public.admin_duty(p_id uuid, p_status text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_me public.users;
    v_row public.users;
begin
    v_me := public.me();
    if v_me.role <> 'admin' then
        raise exception 'Administrators only' using errcode = '42501';
    end if;

    update public.users
       set duty_status = p_status::public.duty_status
     where id = p_id and role = 'staff'
    returning * into v_row;

    if v_row.id is null then
        raise exception 'Staff not found' using errcode = 'P0002';
    end if;

    perform public.bump_signal();
    return public.user_json(v_row);
end
$$;

-- ---------- 居民 ----------
create or replace function public.admin_residents()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
    if not public.is_admin() then
        raise exception 'Administrators only' using errcode = '42501';
    end if;

    return coalesce((
        select jsonb_agg(public.user_json(u) order by u.name)
          from public.users u
         where u.role = 'resident'
    ), '[]'::jsonb);
end
$$;

create or replace function public.admin_resident_save(p_id uuid default null, p_payload jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_me public.users;
    v_email text := lower(trim(coalesce(p_payload ->> 'email', '')));
    v_row public.users;
begin
    v_me := public.me();
    if v_me.role <> 'admin' then
        raise exception 'Administrators only' using errcode = '42501';
    end if;

    if p_id is null then
        select * into v_row from public.users where email = v_email;
        if v_row.id is null then
            raise exception 'Create the login account in Supabase Authentication first, then add the resident profile'
                using errcode = '23505';
        end if;
        p_id := v_row.id;
    end if;

    update public.users
       set name = coalesce(nullif(trim(p_payload ->> 'name'), ''), name),
           phone = coalesce(p_payload ->> 'phone', phone),
           email = coalesce(nullif(v_email, ''), email),
           archived = coalesce((p_payload ->> 'archived')::boolean, archived)
     where id = p_id and role = 'resident'
    returning * into v_row;

    if v_row.id is null then
        raise exception 'Resident not found' using errcode = 'P0002';
    end if;

    perform public.bump_signal();
    return public.user_json(v_row);
end
$$;

-- ---------- 待审的申请 ----------
create or replace function public.admin_requests()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
    if not public.is_admin() then
        raise exception 'Administrators only' using errcode = '42501';
    end if;

    return coalesce((
        select jsonb_agg(jsonb_build_object(
                   'ticket_id', t.id,
                   'ticket_no', t.ticket_no,
                   'ticket_title', t.details ->> 'title',
                   'request', item
               ) order by t.id desc)
          from public.tickets t
         cross join lateral jsonb_array_elements(coalesce(t.details -> 'requests', '[]'::jsonb)) item
         where t.removed = false
           and coalesce(item ->> 'status', 'pending') = 'pending'
    ), '[]'::jsonb);
end
$$;

-- ---------- 社区审核 ----------
create or replace function public.admin_moderation()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
    if not public.is_admin() then
        raise exception 'Administrators only' using errcode = '42501';
    end if;

    return coalesce((
        select jsonb_agg(jsonb_build_object(
                   'id', p.id,
                   'title', p.title,
                   'body', p.body,
                   'topic', p.topic,
                   'author', p.author,
                   'parent', p.parent,
                   'created_at', p.created_at,
                   'name', u.name,
                   'likes', (select count(*) from public.reactions r where r.post_id = p.id and r.liked),
                   'reports', coalesce((
                       select jsonb_agg(jsonb_build_object(
                                  'category', r.report_category,
                                  'description', r.report_description
                              ) order by r.user_id)
                         from public.reactions r
                        where r.post_id = p.id and r.flagged
                   ), '[]'::jsonb)
               ) order by p.id desc)
          from public.posts p
          join public.users u on u.id = p.author
         where exists (select 1 from public.reactions r where r.post_id = p.id and r.flagged)
    ), '[]'::jsonb);
end
$$;

create or replace function public.admin_hide_post(p_post bigint, p_reason text default null, p_notice boolean default false)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_me public.users;
begin
    v_me := public.me();
    if v_me.role <> 'admin' then
        raise exception 'Administrators only' using errcode = '42501';
    end if;

    update public.posts
       set hidden = true,
           moderator = v_me.id,
           reason = left(coalesce(p_reason, ''), 500),
           moderated_at = now()
     where id = p_post;

    if not found then
        raise exception 'Post not found' using errcode = 'P0002';
    end if;

    perform public.bump_signal();
end
$$;

create or replace function public.admin_dismiss_report(p_post bigint)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_me public.users;
begin
    v_me := public.me();
    if v_me.role <> 'admin' then
        raise exception 'Administrators only' using errcode = '42501';
    end if;

    update public.reactions set flagged = false where post_id = p_post and flagged;
    perform public.bump_signal();
end
$$;

-- ---------- 工单编辑与删除 ----------
create or replace function public.admin_ticket_edit(p_id bigint, p_payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_me public.users;
    v_t public.tickets;
    v_d jsonb;
begin
    v_me := public.me();
    if v_me.role <> 'admin' then
        raise exception 'Administrators only' using errcode = '42501';
    end if;

    select * into v_t from public.tickets where id = p_id and removed = false;
    if v_t.id is null then
        raise exception 'Report unavailable' using errcode = 'P0002';
    end if;

    v_d := coalesce(v_t.details, '{}'::jsonb);

    if p_payload ? 'priority' then
        v_d := v_d || jsonb_build_object('priority', p_payload ->> 'priority');
    end if;
    if p_payload ? 'due_at' then
        v_d := v_d || jsonb_build_object('due_at', p_payload -> 'due_at');
    end if;
    if p_payload ? 'assignee_id' then
        v_d := v_d || jsonb_build_object('assignee_id', p_payload -> 'assignee_id');
    end if;

    update public.tickets
       set details = v_d,
           version = version + 1
     where id = p_id;

    perform public.log_event(p_id, v_t.status::text, v_t.status::text,
        coalesce(nullif(p_payload ->> 'note', ''), 'Edited by administrator'));
    perform public.bump_signal();
    return public.ticket_bundle(p_id);
end
$$;

create or replace function public.admin_ticket_delete(p_id bigint)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_me public.users;
begin
    v_me := public.me();
    if v_me.role <> 'admin' then
        raise exception 'Administrators only' using errcode = '42501';
    end if;

    update public.tickets set removed = true, version = version + 1 where id = p_id;
    if not found then
        raise exception 'Report unavailable' using errcode = 'P0002';
    end if;

    perform public.bump_signal();
end
$$;

-- ---------- 统计 ----------
create or replace function public.admin_stats()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
    if not public.is_admin() and not public.is_staff() then
        raise exception 'Staff only' using errcode = '42501';
    end if;
    return public.statistics();
end
$$;

grant execute on function
    public.admin_staff(boolean), public.admin_staff_save(uuid, jsonb), public.admin_staff_delete(uuid),
    public.admin_duty(uuid, text), public.admin_residents(), public.admin_resident_save(uuid, jsonb),
    public.admin_requests(), public.admin_moderation(), public.admin_hide_post(bigint, text, boolean),
    public.admin_dismiss_report(bigint), public.admin_ticket_edit(bigint, jsonb),
    public.admin_ticket_delete(bigint), public.admin_stats()
to authenticated;
