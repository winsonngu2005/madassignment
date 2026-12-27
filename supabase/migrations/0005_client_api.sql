-- MyHanns 客户端读取接口
-- 这一层是给 Flutter 和网页直接调的只读或轻写接口，形状照着原 PHP 返回的 JSON 做，
-- 目的是让客户端换掉传输层时不用改界面代码。
-- 依赖 0001 到 0004。

-- 把工单行和 details 拼平成原来的形状：界面里是 t['title'] 这种直接取键
create or replace function public.ticket_json(t public.tickets)
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select coalesce(t.details, '{}'::jsonb) || (to_jsonb(t) - 'details')
$$;

-- 当前用户能看的全部工单，新的在前
create or replace function public.list_tickets(p_scope text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
    v_out jsonb;
begin
    perform public.me();

    select coalesce(jsonb_agg(public.ticket_json(t) order by t.id desc), '[]'::jsonb)
      into v_out
      from public.tickets t
     where t.removed = false
       and public.can_see_ticket(t)
       and (
            p_scope is null
            or p_scope <> 'own'
            or t.assignee_id = auth.uid()
            or t.co_assignee_id = auth.uid()
       );

    return v_out;
end
$$;

-- 分类、区域、职业，App 报修页的下拉来源
create or replace function public.catalogue()
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select jsonb_build_object(
        'categories', coalesce((select jsonb_agg(to_jsonb(c) order by c.id) from public.categories c), '[]'::jsonb),
        'zones', '["A","B"]'::jsonb,
        'professions', '["electrician","sanitation","maintenance","noise_control","plumber","gardener","cleaner","security","lift_technician","pest_control","plumbing_electrical_repair","masonry_odd_job"]'::jsonb
    )
$$;

-- 公告和论坛列表，p_notice 为真就取公告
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
                   'id', p.id,
                   'title', p.title,
                   'body', p.body,
                   'topic', p.topic,
                   'author', p.author,
                   'parent', p.parent,
                   'created_at', p.created_at,
                   'name', u.name,
                   'likes', (select count(*) from public.reactions r where r.post_id = p.id and r.liked),
                   'liked', exists (select 1 from public.reactions r where r.post_id = p.id and r.user_id = auth.uid() and r.liked)
               ) as item
          from public.posts p
          join public.users u on u.id = p.author
         where p.hidden = false
           and (p.topic = 'Notice') = p_notice
           and (p.parent is null or exists (select 1 from public.posts root where root.id = p.parent and root.hidden = false))
      ) s
$$;

-- 点赞是开关，点一次亮，再点一次灭
create or replace function public.post_like(p_post bigint)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_uid uuid := auth.uid();
    v_liked boolean;
begin
    perform public.me();
    select liked into v_liked from public.reactions where post_id = p_post and user_id = v_uid;
    insert into public.reactions as r (post_id, user_id, liked)
    values (p_post, v_uid, not coalesce(v_liked, false))
    on conflict (post_id, user_id) do update set liked = not coalesce(r.liked, false);

    perform public.bump_signal();
end
$$;

-- 版本号，客户端每三秒问一次，变了就刷新
create or replace function public.change_revision()
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select revision from public.change_signal where id = 1
$$;

-- 改自己的资料。要改密码就在客户端先验一次旧密码，再调 Auth 的 updateUser
create or replace function public.update_me(p_name text, p_phone text default null, p_alerts boolean default null)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_me public.users;
begin
    v_me := public.me();

    if coalesce(trim(p_name), '') = '' then
        raise exception 'Enter your full name';
    end if;

    update public.users
       set name = left(trim(p_name), 100),
           phone = left(coalesce(p_phone, phone, ''), 25),
           alerts = coalesce(p_alerts, alerts)
     where id = v_me.id
    returning * into v_me;

    perform public.bump_signal();
    return public.user_json(v_me);
end
$$;

-- 用户资料的统一出口，去掉枚举转换的麻烦
create or replace function public.user_json(u public.users)
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select to_jsonb(u) || jsonb_build_object('alerts', u.alerts, 'archived', u.archived)
$$;

-- 注册推送设备，同一个 fid 重复登记就更新
create or replace function public.push_device(p_fid text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_me public.users;
begin
    v_me := public.me();
    if coalesce(trim(p_fid), '') = '' then
        return;
    end if;

    insert into public.push_devices (fid, user_id, last_inbox_id)
    values (left(p_fid, 255), v_me.id, coalesce((select max(id) from public.inbox where user_id = v_me.id), 0))
    on conflict (fid) do update set user_id = excluded.user_id;
end
$$;

-- 工单读取改成拼平版本，界面直接取键
create or replace function public.ticket_bundle(p_id bigint)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
    v_me public.users;
    v_t public.tickets;
    v_logs jsonb;
begin
    v_me := public.me();
    select * into v_t from public.tickets where id = p_id;
    if v_t.id is null then
        raise exception 'Report unavailable' using errcode = 'P0002';
    end if;
    if not public.can_see_ticket(v_t) then
        raise exception 'Report unavailable' using errcode = 'P0002';
    end if;

    select coalesce(jsonb_agg(e.details || jsonb_build_object('id', e.id, 'ticket_id', e.ticket_id) order by e.id), '[]'::jsonb)
      into v_logs
      from public.events e
     where e.ticket_id = p_id
       and (v_me.role <> 'resident' or coalesce((e.details ->> 'internal')::boolean, false) = false);

    return jsonb_build_object(
        'ticket', public.ticket_json(v_t),
        'logs', v_logs,
        'rating', v_t.details -> 'rating'
    );
end
$$;

-- 后台首页的统计，先给个够用的版本：各状态数量、按天趋势、分类分布
create or replace function public.statistics()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
    v_me public.users;
begin
    v_me := public.me();
    if v_me.role <> 'admin' then
        raise exception 'Permission denied' using errcode = '42501';
    end if;

    return jsonb_build_object(
        'summary', (
            select jsonb_build_object(
                'total', count(*),
                'pending', count(*) filter (where status = 'pending'),
                'accepted', count(*) filter (where status = 'accepted'),
                'in_progress', count(*) filter (where status = 'in_progress'),
                'completed', count(*) filter (where status = 'completed'),
                'cancelled', count(*) filter (where status = 'cancelled'),
                'rejected', count(*) filter (where status = 'rejected'),
                'overdue', count(*) filter (where status in ('accepted','in_progress') and (details ->> 'due_at')::timestamptz < now()),
                'avg_stars', (select round(avg((details #>> '{rating,stars}')::numeric), 1) from public.tickets where details ? 'rating')
            )
            from public.tickets where removed = false
        ),
        'categories', (
            select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'code', c.code, 'name', c.name, 'count', coalesce(x.n, 0)) order by c.id), '[]'::jsonb)
              from public.categories c
              left join (select category_id, count(*) n from public.tickets where removed = false group by category_id) x on x.category_id = c.id
        ),
        'trend', (
            select coalesce(jsonb_agg(jsonb_build_object('date', d::date, 'count', coalesce(t.n, 0)) order by d), '[]'::jsonb)
              from generate_series(current_date - interval '29 days', current_date, interval '1 day') d
              left join (
                  select (created_at at time zone 'Asia/Kuala_Lumpur')::date as day, count(*) n
                    from public.tickets where removed = false group by 1
              ) t on t.day = d::date
        )
    );
end
$$;

grant execute on function
    public.ticket_json(public.tickets), public.user_json(public.users),
    public.list_tickets(text), public.catalogue(), public.feed(boolean),
    public.post_like(bigint), public.change_revision(),
    public.update_me(text, text, boolean), public.push_device(text),
    public.ticket_bundle(bigint), public.statistics()
to authenticated;
