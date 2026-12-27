-- 0006 修工单详情：时间线补上时间戳和完工照片
-- 之前的 ticket_bundle 只回 events.details 里的键，日志缺少 created_at 和 photo_urls，
-- 客户端 Detail 页读到 null 会直接崩。这里重写这一个函数，其余不动。
-- 整份复制到 SQL Editor 跑一次即可，create or replace 是幂等的。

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

    select coalesce(jsonb_agg(
               e.details || jsonb_build_object(
                   'id', e.id,
                   'ticket_id', e.ticket_id,
                   'created_at', e.created_at,
                   'photo_urls', coalesce(
                       e.details -> 'photo_urls',
                       case
                           when e.details ->> 'to_status' = 'completed' then
                               (select coalesce(jsonb_agg(m.storage_path order by m.id), '[]'::jsonb)
                                  from public.media m
                                 where m.ticket_id = p_id
                                   and m.created_at between e.created_at - interval '5 minutes' and e.created_at)
                           else '[]'::jsonb
                       end
                   )
               ) order by e.id), '[]'::jsonb)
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

grant execute on function public.ticket_bundle(bigint) to authenticated;
