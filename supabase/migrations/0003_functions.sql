-- MyHanns 业务函数
-- 目标：把 PHP 里那些流程搬到 PostgreSQL，客户端用 rpc 调一次就能完成一个动作。
-- 工单的业务字段仍然放在 details 这个 jsonb 里，键名和 PHP 版本保持一致，
-- 这样以后重写客户端时对照着改就行，不用重新设计数据形状。
--
-- 依赖 0001 与 0002。执行顺序：0001、0002、0003、0004。

-- ---------- 通用小工具 ----------

-- 当前登录用户在本系统里的档案；没档案就报错
create or replace function public.me()
returns public.users
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
    u public.users;
begin
    if auth.uid() is null then
        raise exception 'Not signed in' using errcode = '28000';
    end if;
    select * into u from public.users where id = auth.uid();
    if u.id is null then
        raise exception 'Profile missing for this account' using errcode = '28000';
    end if;
    return u;
end
$$;

-- 时间统一按吉隆坡时区写入，和原来 PHP 用 +08:00 的口径一致
create or replace function public.klt_now()
returns timestamptz
language sql
stable
as $$
    select now()
$$;

-- 版本号自增，客户端靠它判断要不要刷新
create or replace function public.bump_signal()
returns void
language sql
security definer
set search_path = public, pg_temp
as $$
    update public.change_signal
       set revision = md5(clock_timestamp()::text)
     where id = 1
$$;

-- 写一条站内消息，等于 PHP 里的 notify()
create or replace function public.notify_user(p_user uuid, p_message text, p_ticket bigint)
returns void
language sql
security definer
set search_path = public, pg_temp
as $$
    insert into public.inbox (user_id, message, ticket_id)
    values (p_user, left(p_message, 255), p_ticket)
$$;

-- 只在有人看的时候提醒，自己操作自己不用提醒
create or replace function public.notify_others(p_users uuid[], p_message text, p_ticket bigint)
returns void
language sql
security definer
set search_path = public, pg_temp
as $$
    insert into public.inbox (user_id, message, ticket_id)
    select distinct uid, left(p_message, 255), p_ticket
      from unnest(p_users) as uid
     where uid is not null and uid <> auth.uid()
$$;

-- 工单变更写一条事件日志，等于 PHP 里的 saveTicket 里那段 insert events
create or replace function public.log_event(
    p_ticket bigint,
    p_from text,
    p_to text,
    p_note text,
    p_internal boolean default false,
    p_extra jsonb default '{}'::jsonb
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    actor_name text;
begin
    select name into actor_name from public.users where id = auth.uid();
    insert into public.events (ticket_id, actor_id, details)
    values (
        p_ticket,
        auth.uid(),
        jsonb_build_object(
            'from_status', p_from,
            'to_status', p_to,
            'note', p_note,
            'actor_name', coalesce(actor_name, 'MyHanns'),
            'internal', p_internal
        ) || p_extra
    );
end
$$;

-- 按区域和职业找当下可派的技工，等于 PHP 里的 candidates()
create or replace function public.candidates(p_zone text, p_profession text)
returns uuid[]
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select coalesce(array_agg(id order by id), '{}')
      from public.users
     where role = 'staff'
       and archived = false
       and duty_status = 'on_duty'
       and zones ? p_zone
       and professions ? p_profession
$$;

-- 工单可见性收紧一版：技工只能看指派给自己的，或者待接单里公开的、被派给自己的。
-- 0002 里那版把所有待接单的工单都放给当班技工，范围偏大，这里换掉。
create or replace function public.can_see_ticket(t public.tickets)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select case
        when public.is_admin() then true
        when t.removed then false
        when t.resident_id = auth.uid() then true
        when public.is_staff() then (
            t.assignee_id = auth.uid()
            or t.co_assignee_id = auth.uid()
            or (
                t.status = 'pending'
                and (
                    coalesce((t.details ->> 'is_public')::boolean, false)
                    or coalesce(t.details -> 'offered_staff_ids', '[]'::jsonb) ? auth.uid()::text
                )
            )
        )
        else false
    end
$$;

-- ---------- 新账号自动建档 ----------
-- 在 Supabase 里注册账号只写 auth.users，业务档案要我们自己补一行，
-- 这个触发器负责补，角色从注册时带的 metadata 里取，没带就当居民。
create or replace function public.on_auth_user_created()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_role public.user_role;
    v_name text;
begin
    begin
        v_role := coalesce((new.raw_user_meta_data ->> 'role')::public.user_role, 'resident');
    exception when others then
        v_role := 'resident';
    end;

    v_name := coalesce(
        nullif(new.raw_user_meta_data ->> 'name', ''),
        split_part(new.email, '@', 1)
    );

    insert into public.users (id, role, name, email, phone)
    values (new.id, v_role, v_name, new.email, coalesce(new.raw_user_meta_data ->> 'phone', ''))
    on conflict (id) do nothing;

    return new;
end
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
    after insert on auth.users
    for each row execute function public.on_auth_user_created();

-- ---------- 居民提交报修 ----------
-- 对应 PHP 的 submitReport()，多了两件事：照片只登记路径，实际文件由客户端传到 Storage；
-- 幂等键存在 submissions 表，重复提交同一个 nonce 直接返回原来那张单。
create or replace function public.submit_report(
    p_category_id int,
    p_zone text,
    p_priority text,
    p_title text,
    p_location text,
    p_description text,
    p_nonce text,
    p_photos text[] default '{}',
    p_lat double precision default null,
    p_lng double precision default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_me public.users;
    v_cat public.categories;
    v_no text;
    v_id bigint;
    v_details jsonb;
    v_offer uuid[];
    v_hash text;
    v_old public.submissions;
begin
    v_me := public.me();

    if v_me.role <> 'resident' then
        raise exception 'Only residents can submit a report' using errcode = '42501';
    end if;

    if p_nonce is null or length(p_nonce) = 0 or length(p_nonce) > 80 then
        raise exception 'Missing submission ID';
    end if;

    v_hash := md5(coalesce(p_category_id::text, '') || '|' || coalesce(p_zone, '') || '|' ||
                  coalesce(p_title, '') || '|' || coalesce(p_description, '') || '|' ||
                  coalesce(array_to_string(p_photos, ','), ''));

    select * into v_old
      from public.submissions
     where user_id = v_me.id and nonce = p_nonce;

    if v_old.nonce is not null then
        if v_old.fingerprint is distinct from v_hash then
            raise exception 'Submission ID already used' using errcode = '23505';
        end if;
        return public.ticket_bundle(v_old.ticket_id);
    end if;

    select * into v_cat from public.categories where id = p_category_id;
    if v_cat.id is null then
        raise exception 'Choose a category';
    end if;
    if p_zone not in ('A', 'B') then
        raise exception 'Check zone';
    end if;
    if p_priority not in ('low', 'normal', 'urgent') then
        raise exception 'Check priority';
    end if;
    if p_lat is not null and abs(p_lat) > 90 then
        raise exception 'Check latitude';
    end if;
    if p_lng is not null and abs(p_lng) > 180 then
        raise exception 'Check longitude';
    end if;

    v_no := 'CS-' || to_char(now() at time zone 'Asia/Kuala_Lumpur', 'YYYYMMDD') || '-' ||
            upper(substr(md5(random()::text || clock_timestamp()::text), 1, 8));

    v_offer := public.candidates(p_zone, v_cat.profession);

    v_details := jsonb_build_object(
        'zone', p_zone,
        'title', left(coalesce(p_title, ''), 140),
        'location_desc', left(coalesce(p_location, ''), 255),
        'description', left(coalesce(p_description, ''), 3000),
        'priority', p_priority,
        'category_code', v_cat.code,
        'category_name', v_cat.name,
        'profession', v_cat.profession,
        'sla_hours', v_cat.sla_hours,
        'resident_name', v_me.name,
        'status', 'pending',
        'acceptance_status', 'not_ready',
        'offered_staff_ids', to_jsonb(v_offer),
        'auto_assigned', coalesce(array_length(v_offer, 1), 0) > 0,
        'is_public', coalesce(v_cat.code, '') = 'others',
        'assignee_id', null,
        'co_assignee_id', null,
        'requests', '[]'::jsonb,
        'work_tasks', '[]'::jsonb,
        'photo_urls', to_jsonb(coalesce(p_photos, '{}')),
        'handoff_count', 0,
        'created_at', to_char(now() at time zone 'Asia/Kuala_Lumpur', 'YYYY-MM-DD HH24:MI:SS')
    );

    if p_lat is not null and p_lng is not null then
        v_details := v_details || jsonb_build_object('lat', p_lat, 'lng', p_lng);
    end if;

    insert into public.tickets (resident_id, category_id, ticket_no, status, details)
    values (v_me.id, v_cat.id, v_no, 'pending', v_details)
    returning id into v_id;

    if coalesce(array_length(p_photos, 1), 0) > 0 then
        insert into public.media (ticket_id, storage_path)
        select v_id, unnest(p_photos);
    end if;

    insert into public.submissions (user_id, nonce, fingerprint, ticket_id)
    values (v_me.id, p_nonce, v_hash, v_id);

    perform public.log_event(v_id, null, 'pending', 'Report received');

    perform public.notify_user(v_me.id, v_no || ' · ' || 'pending', v_id);
    perform public.notify_others(v_offer, v_no || ' · pending', v_id);
    if coalesce(array_length(v_offer, 1), 0) = 0 then
        perform public.notify_others(
            (select coalesce(array_agg(id), '{}') from public.users where role = 'admin' and archived = false),
            v_no || ' · pending', v_id);
    end if;

    perform public.bump_signal();

    return public.ticket_bundle(v_id);
end
$$;

-- ---------- 读取一张工单 ----------
-- 返回工单本身、日志和评分，对应 PHP 的 bundle()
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

    select coalesce(jsonb_agg(e.details order by e.id), '[]'::jsonb)
      into v_logs
      from public.events e
     where e.ticket_id = p_id
       and (v_me.role <> 'resident' or coalesce((e.details ->> 'internal')::boolean, false) = false);

    return jsonb_build_object(
        'ticket', to_jsonb(v_t) || jsonb_build_object('details', v_t.details),
        'logs', v_logs,
        'rating', v_t.details -> 'rating'
    );
end
$$;

-- ---------- 工单动作分发 ----------
-- 对应 PHP 的 transition()。没有搬过来的动作会明确报错，不会静默失败。
create or replace function public.ticket_action(
    p_id bigint,
    p_action text,
    p_payload jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_me public.users;
    v_t public.tickets;
    v_d jsonb;
    v_from text;
    v_note text;
    v_worker public.users;
    v_tasks jsonb;
    v_idx int;
    v_photos text[];
    v_uid uuid;
begin
    v_me := public.me();
    select * into v_t from public.tickets where id = p_id for update;
    if v_t.id is null then
        raise exception 'Report unavailable' using errcode = 'P0002';
    end if;
    if not public.can_see_ticket(v_t) then
        raise exception 'Report unavailable' using errcode = 'P0002';
    end if;

    v_d := v_t.details;
    v_from := v_t.status::text;
    v_note := coalesce(p_payload ->> 'note', '');
    v_tasks := coalesce(v_d -> 'work_tasks', '[]'::jsonb);

    -- 乐观锁，客户端把读到的 version 带回来
    if p_payload ? 'version' and (p_payload ->> 'version')::int <> v_t.version then
        raise exception 'Ticket changed. Refresh and retry.' using errcode = '40001';
    end if;

    -- ---------- 接单 ----------
    if p_action = 'accept' then
        if v_me.role <> 'staff' then
            raise exception 'Only staff can accept' using errcode = '42501';
        end if;
        if v_from <> 'pending' then
            raise exception 'Already taken' using errcode = '23505';
        end if;
        if v_me.duty_status <> 'on_duty' or v_me.archived then
            raise exception 'Choose an available worker' using errcode = '23505';
        end if;

        v_d := v_d || jsonb_build_object(
            'assignee_id', v_me.id,
            'assignee_name', v_me.name,
            'co_assignee_id', null,
            'co_assignee_name', null,
            'offered_staff_ids', '[]'::jsonb,
            'is_public', false,
            'manual_pool', false,
            'accepted_at', now(),
            'due_at', now() + make_interval(hours => coalesce((v_d ->> 'sla_hours')::int, 24))
        );

        if jsonb_array_length(v_tasks) = 0 then
            v_tasks := jsonb_build_array(jsonb_build_object(
                'id', 1,
                'sequence_no', 1,
                'task_code', v_d ->> 'category_code',
                'task_label', initcap(replace(coalesce(v_d ->> 'category_code', 'task'), '_', ' ')),
                'assignee_id', v_me.id,
                'assignee_name', v_me.name,
                'task_status', 'ready'
            ));
            v_d := v_d || jsonb_build_object('work_tasks', v_tasks);
        end if;

        v_note := 'Assigned to ' || v_me.name;
        update public.tickets
           set status = 'accepted', assignee_id = v_me.id, details = v_d, version = version + 1
         where id = p_id;

    -- ---------- 开工 ----------
    elsif p_action = 'start' then
        if v_from <> 'accepted' then
            raise exception 'Already started' using errcode = '23505';
        end if;
        if v_t.assignee_id is distinct from v_me.id and v_t.co_assignee_id is distinct from v_me.id then
            raise exception 'Work is no longer assigned' using errcode = '42501';
        end if;

        v_idx := public.current_task_index(v_tasks);
        if v_idx is null then
            raise exception 'Work is no longer assigned' using errcode = '23505';
        end if;

        v_tasks := jsonb_set(v_tasks, array[v_idx::text, 'task_status'], '"in_progress"');
        v_d := v_d || jsonb_build_object('work_tasks', v_tasks);
        v_note := 'Work started';
        update public.tickets
           set status = 'in_progress', details = v_d, version = version + 1
         where id = p_id;

    -- ---------- 完工 ----------
    elsif p_action = 'complete' then
        if v_from <> 'in_progress' then
            raise exception 'Start work first' using errcode = '23505';
        end if;
        if v_t.assignee_id is distinct from v_me.id and v_t.co_assignee_id is distinct from v_me.id then
            raise exception 'Work is no longer assigned' using errcode = '42501';
        end if;

        v_photos := coalesce((select array_agg(value) from jsonb_array_elements_text(coalesce(p_payload -> 'photos', '[]'::jsonb))), '{}');
        if coalesce(array_length(v_photos, 1), 0) = 0 then
            raise exception 'Attach a completion photo';
        end if;

        insert into public.media (ticket_id, storage_path)
        select p_id, unnest(v_photos);

        v_idx := public.current_task_index(v_tasks);
        if v_idx is not null then
            v_tasks := jsonb_set(v_tasks, array[v_idx::text, 'task_status'], '"completed"');
        end if;

        v_d := v_d || jsonb_build_object(
            'work_tasks', v_tasks,
            'completed_at', now(),
            'acceptance_status', 'awaiting_acceptance',
            'acceptance_due_at', now() + interval '48 hours'
        );

        v_note := coalesce(nullif(v_note, ''), 'Work completed');
        update public.tickets
           set status = 'completed',
               details = v_d,
               review_due = now() + interval '48 hours',
               version = version + 1
         where id = p_id;

    -- ---------- 居民确认或要求返工 ----------
    elsif p_action in ('confirm', 'rework') then
        if v_me.role <> 'resident' then
            raise exception 'Only the resident can review' using errcode = '42501';
        end if;
        if v_d ->> 'acceptance_status' <> 'awaiting_acceptance' then
            raise exception 'Review period closed' using errcode = '23505';
        end if;
        if (v_d ->> 'acceptance_due_at')::timestamptz <= now() then
            raise exception 'Review period closed' using errcode = '23505';
        end if;

        if p_action = 'confirm' then
            v_d := v_d || jsonb_build_object(
                'acceptance_status', 'accepted',
                'confirmed_at', now()
            );
            v_note := 'Repair confirmed';
        else
            v_note := nullif(v_note, '');
            if v_note is null then
                raise exception 'Tell us what needs rework';
            end if;
            v_d := v_d || jsonb_build_object(
                'rework_reason', v_note,
                'acceptance_status', 'rework',
                'acceptance_due_at', null,
                'completed_at', null,
                'due_at', null
            );
            if v_t.assignee_id is not null
               and exists (select 1 from public.users where id = v_t.assignee_id and archived = false and duty_status = 'on_duty') then
                update public.tickets set status = 'accepted', review_due = null, details = v_d, version = version + 1 where id = p_id;
            else
                v_d := v_d || jsonb_build_object('admin_attention', true);
                update public.tickets set status = 'pending', review_due = null, details = v_d, version = version + 1 where id = p_id;
            end if;

            perform public.notify_user(v_t.assignee_id, v_t.ticket_no || ' · rework', p_id);
            perform public.log_event(p_id, v_from, (select status::text from public.tickets where id = p_id), v_note);
            perform public.bump_signal();
            return public.ticket_bundle(p_id);
        end if;

        update public.tickets set status = 'completed', details = v_d, version = version + 1 where id = p_id;

    -- ---------- 评分 ----------
    elsif p_action = 'rate' then
        if v_me.role <> 'resident' then
            raise exception 'Only the resident can rate' using errcode = '42501';
        end if;
        if v_d ->> 'acceptance_status' <> 'accepted' then
            raise exception 'Rating unavailable' using errcode = '23505';
        end if;
        if v_d ? 'rating' then
            raise exception 'Rating unavailable' using errcode = '23505';
        end if;
        if coalesce((p_payload ->> 'stars')::int, 0) not between 1 and 5 then
            raise exception 'Choose 1 to 5 stars';
        end if;

        v_d := v_d || jsonb_build_object('rating', jsonb_build_object(
            'ticket_id', p_id,
            'resident_id', v_me.id,
            'stars', (p_payload ->> 'stars')::int,
            'comment', left(coalesce(p_payload ->> 'comment', ''), 500),
            'created_at', now()
        ));
        v_note := 'Feedback received';
        update public.tickets set status = 'completed', details = v_d, version = version + 1 where id = p_id;

    -- ---------- 居民取消 ----------
    elsif p_action = 'cancel' then
        if v_from not in ('pending', 'accepted') then
            raise exception 'Cannot close ticket' using errcode = '23505';
        end if;
        if v_me.role = 'resident' and v_t.resident_id <> v_me.id then
            raise exception 'Not your ticket' using errcode = '42501';
        end if;
        v_note := coalesce(nullif(v_note, ''), 'Cancelled by resident');
        v_d := v_d || jsonb_build_object('cancelled_reason', v_note, 'cancelled_at', now());
        update public.tickets set status = 'cancelled', details = v_d, version = version + 1 where id = p_id;

    -- ---------- 管理员拒单 ----------
    elsif p_action = 'reject' then
        if v_me.role <> 'admin' then
            raise exception 'Only an administrator can reject' using errcode = '42501';
        end if;
        v_note := coalesce(nullif(v_note, ''), 'Rejected');
        v_d := v_d || jsonb_build_object('reject_reason', v_note);
        update public.tickets set status = 'rejected', details = v_d, version = version + 1 where id = p_id;

    -- ---------- 管理员派工或改派 ----------
    elsif p_action in ('assign', 'reassign') then
        if v_me.role <> 'admin' then
            raise exception 'Only an administrator can assign' using errcode = '42501';
        end if;
        if v_from not in ('pending', 'accepted', 'in_progress') then
            raise exception 'Ticket closed' using errcode = '23505';
        end if;

        select * into v_worker from public.users
         where id = (p_payload ->> 'assignee_id')::uuid
           and role = 'staff' and archived = false and duty_status = 'on_duty';
        if v_worker.id is null then
            raise exception 'Choose an available worker' using errcode = '23505';
        end if;

        v_d := v_d || jsonb_build_object(
            'assignee_id', v_worker.id,
            'assignee_name', v_worker.name,
            'co_assignee_id', null,
            'co_assignee_name', null,
            'offered_staff_ids', '[]'::jsonb,
            'is_public', false,
            'manual_pool', false,
            'accepted_at', coalesce(v_d -> 'accepted_at', to_jsonb(now())),
            'due_at', coalesce(v_d -> 'due_at', to_jsonb(now() + make_interval(hours => coalesce((v_d ->> 'sla_hours')::int, 24))))
        );

        if jsonb_array_length(v_tasks) = 0 then
            v_tasks := jsonb_build_array(jsonb_build_object(
                'id', 1, 'sequence_no', 1,
                'task_code', v_d ->> 'category_code',
                'task_label', initcap(replace(coalesce(v_d ->> 'category_code', 'task'), '_', ' ')),
                'assignee_id', v_worker.id, 'assignee_name', v_worker.name,
                'task_status', 'ready'
            ));
            v_d := v_d || jsonb_build_object('work_tasks', v_tasks);
        end if;

        v_note := 'Assigned to ' || v_worker.name;
        update public.tickets
           set status = 'accepted', assignee_id = v_worker.id, details = v_d, version = version + 1
         where id = p_id;

    -- ---------- 管理员退回队列 ----------
    elsif p_action = 'release' then
        if v_me.role <> 'admin' then
            raise exception 'Only an administrator can release' using errcode = '42501';
        end if;
        if v_from not in ('pending', 'accepted') then
            raise exception 'Cannot release' using errcode = '23505';
        end if;

        v_d := v_d || jsonb_build_object(
            'assignee_id', null, 'assignee_name', null,
            'co_assignee_id', null, 'co_assignee_name', null,
            'offered_staff_ids', to_jsonb(public.candidates(v_d ->> 'zone', v_d ->> 'profession')),
            'is_public', true, 'manual_pool', true,
            'due_at', null, 'work_tasks', '[]'::jsonb
        );
        v_note := 'Returned to queue';
        update public.tickets set status = 'pending', assignee_id = null, details = v_d, version = version + 1 where id = p_id;

    else
        raise exception 'Action not ported yet: %', p_action using errcode = '0A000';
    end if;

    perform public.log_event(p_id, v_from, (select status::text from public.tickets where id = p_id), v_note);
    perform public.notify_user(v_t.resident_id, v_t.ticket_no || ' · ' || (select status::text from public.tickets where id = p_id), p_id);
    perform public.bump_signal();

    return public.ticket_bundle(p_id);
end
$$;

-- 找当前该推进的那条任务，对应 PHP 里那段 foreach
create or replace function public.current_task_index(p_tasks jsonb)
returns int
language plpgsql
immutable
as $$
declare
    i int := 0;
    job jsonb;
begin
    for job in select * from jsonb_array_elements(coalesce(p_tasks, '[]'::jsonb)) loop
        if (job ->> 'task_status') in ('ready', 'in_progress') then
            return i;
        end if;
        i := i + 1;
    end loop;
    return null;
end
$$;

-- ---------- 论坛：发帖、点赞、举报 ----------
create or replace function public.post_create(p_title text, p_body text, p_topic text default 'general', p_parent bigint default null)
returns bigint
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_me public.users;
    v_id bigint;
begin
    v_me := public.me();
    if length(coalesce(p_body, '')) = 0 then
        raise exception 'Write something first';
    end if;
    insert into public.posts (author, topic, title, body, parent)
    values (v_me.id, left(coalesce(p_topic, 'general'), 40), left(coalesce(p_title, ''), 140), p_body, p_parent)
    returning id into v_id;

    perform public.bump_signal();
    return v_id;
end
$$;

create or replace function public.post_react(p_post bigint, p_liked boolean default null, p_flag boolean default null, p_category text default null, p_description text default null)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_me public.users;
begin
    v_me := public.me();
    insert into public.reactions as r (post_id, user_id, liked, flagged, report_category, report_description)
    values (p_post, v_me.id, coalesce(p_liked, false), coalesce(p_flag, false),
            case when coalesce(p_flag, false) then left(p_category, 32) else null end,
            case when coalesce(p_flag, false) then left(p_description, 500) else null end)
    on conflict (post_id, user_id) do update
        set liked = coalesce(p_liked, r.liked),
            flagged = coalesce(p_flag, r.flagged),
            report_category = case when coalesce(p_flag, false) then left(p_category, 32) else r.report_category end,
            report_description = case when coalesce(p_flag, false) then left(p_description, 500) else r.report_description end;

    perform public.bump_signal();
end
$$;

-- ---------- 管理员的批量读取 ----------
create or replace function public.admin_counts()
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select jsonb_build_object(
        'unassigned', (select count(*) from public.tickets t
                        where t.status = 'pending' and t.removed = false
                          and t.assignee_id is null
                          and coalesce((t.details -> 'offered_staff_ids')::text, '[]') = '[]'),
        'requests', (select coalesce(count(*), 0) from public.tickets t
                      where t.removed = false
                        and (t.details -> 'requests') @> '[{"status":"pending"}]'::jsonb)
    )
$$;

-- ---------- 授权 ----------
grant execute on function
    public.me(), public.ticket_bundle(bigint), public.submit_report(int, text, text, text, text, text, text, text[], double precision, double precision),
    public.ticket_action(bigint, text, jsonb), public.post_create(text, text, text, bigint),
    public.post_react(bigint, boolean, boolean, text, text), public.admin_counts(),
    public.candidates(text, text), public.current_task_index(jsonb)
to authenticated;
