-- 0008 把后台统计补齐
-- 原来的 statistics() 只回了 summary、categories、trend 三块，
-- 网页的 Dashboard 还要 avg_hours（按分类的平均处理时长）、summary.avg_hours_all
-- 和 locations（地图点位）。缺了这几块页面会在 .map 上直接崩。
-- 整份贴进 SQL Editor 跑一次即可。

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
                'overdue', count(*) filter (where status in ('accepted', 'in_progress')
                                              and (details ->> 'due_at')::timestamptz < now()),
                'avg_hours_all', (
                    select round(avg(extract(epoch from
                               ((details ->> 'completed_at')::timestamptz - (details ->> 'accepted_at')::timestamptz)) / 3600)::numeric, 1)
                      from public.tickets
                     where removed = false
                       and status = 'completed'
                       and details ? 'completed_at'
                       and details ? 'accepted_at'
                ),
                'avg_stars', (
                    select round(avg((details #>> '{rating,stars}')::numeric), 1)
                      from public.tickets
                     where removed = false and details ? 'rating'
                )
            )
              from public.tickets
             where removed = false
        ),
        'categories', (
            select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'code', c.code, 'name', c.name, 'count', coalesce(x.n, 0)) order by c.id), '[]'::jsonb)
              from public.categories c
              left join (
                  select category_id, count(*) n
                    from public.tickets
                   where removed = false
                   group by category_id
              ) x on x.category_id = c.id
        ),
        'avg_hours', (
            select coalesce(jsonb_agg(jsonb_build_object(
                       'code', s.code,
                       'name', s.name,
                       'avg_hours', s.avg_hours,
                       'completed', s.completed
                   ) order by s.id), '[]'::jsonb)
              from (
                  select c.id, c.code, c.name,
                         round(avg(extract(epoch from
                             ((t.details ->> 'completed_at')::timestamptz - (t.details ->> 'accepted_at')::timestamptz)) / 3600)::numeric, 1) as avg_hours,
                         count(t.id) as completed
                    from public.categories c
                    left join public.tickets t
                      on t.category_id = c.id
                     and t.removed = false
                     and t.status = 'completed'
                     and t.details ? 'completed_at'
                     and t.details ? 'accepted_at'
                   group by c.id, c.code, c.name
              ) s
        ),
        'trend', (
            select coalesce(jsonb_agg(jsonb_build_object('date', d::date, 'count', coalesce(t.n, 0)) order by d), '[]'::jsonb)
              from generate_series(current_date - interval '29 days', current_date, interval '1 day') d
              left join (
                  select (created_at at time zone 'Asia/Kuala_Lumpur')::date as day, count(*) n
                    from public.tickets
                   where removed = false
                   group by 1
              ) t on t.day = d::date
        ),
        'locations', (
            select coalesce(jsonb_agg(jsonb_build_object(
                       'id', t.id,
                       'ticket_no', t.ticket_no,
                       'lat', (t.details ->> 'lat')::float8,
                       'lng', (t.details ->> 'lng')::float8,
                       'status', t.status,
                       'title', t.details ->> 'title'
                   ) order by t.id desc), '[]'::jsonb)
              from public.tickets t
             where t.removed = false
               and t.details ? 'lat'
               and t.details ? 'lng'
        )
    );
end
$$;

grant execute on function public.statistics() to authenticated;
