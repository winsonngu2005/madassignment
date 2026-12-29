-- 0010 附近设施
-- 目的：补上作业 brief 里 GPS mapping 与 nearest facility locator 的落地点。
-- 客户端传当前坐标，服务端按球面距离排序返回最近的几条；坐标为空时按社区中心算。
-- 依赖 0001 与 0002 的表结构与 RLS 习惯，执行顺序放在 0009 之后。

create table if not exists public.facilities (
    id          bigserial primary key,
    name        text not null,
    kind        text not null default 'other',
    address     text not null default '',
    lat         double precision not null,
    lng         double precision not null,
    created_at  timestamptz not null default now()
);

alter table public.facilities enable row level security;

drop policy if exists facilities_read on public.facilities;
create policy facilities_read on public.facilities
    for select to authenticated using (true);

-- 增删改只留给后台的 service_role，客户端不开放写权限。

create or replace function public.nearby_facilities(
    p_lat double precision default null,
    p_lng double precision default null,
    p_limit integer default 5
)
returns table (
    id bigint,
    name text,
    kind text,
    address text,
    lat double precision,
    lng double precision,
    distance_m double precision
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    with origin as (
        select coalesce(p_lat, 2.3150) as lat,
               coalesce(p_lng, 111.8400) as lng
    )
    select f.id,
           f.name,
           f.kind,
           f.address,
           f.lat,
           f.lng,
           2 * 6371000 * asin(sqrt(
               power(sin(radians(f.lat - o.lat) / 2), 2) +
               cos(radians(o.lat)) * cos(radians(f.lat)) *
               power(sin(radians(f.lng - o.lng) / 2), 2)
           )) as distance_m
      from public.facilities f, origin o
     order by distance_m
     limit greatest(1, least(coalesce(p_limit, 5), 20))
$$;

grant execute on function public.nearby_facilities(double precision, double precision, integer) to authenticated;

insert into public.facilities (name, kind, address, lat, lng)
select seed.name, seed.kind, seed.address, seed.lat, seed.lng
  from (values
    ('Hanns Community Clinic',    'clinic',     'Block A ground floor',            2.3168::double precision, 111.8423::double precision),
    ('Block A Management Office', 'office',     'Block A level 1',                 2.3152::double precision, 111.8401::double precision),
    ('Community Hall',            'hall',       'Beside the courtyard',            2.3139::double precision, 111.8388::double precision),
    ('Bin Centre Zone A',         'waste',      'Service road behind Block A',     2.3146::double precision, 111.8431::double precision),
    ('Sundry Shop 24 Hours',      'shop',       'Jalan Hanns shophouse row',       2.3181::double precision, 111.8395::double precision),
    ('Children Playground',       'recreation', 'Courtyard north side',            2.3132::double precision, 111.8412::double precision),
    ('Bus Stop Jalan Hanns',      'transport',  'Front gate',                      2.3196::double precision, 111.8418::double precision),
    ('Fire Assembly Point',       'safety',     'Open car park east',              2.3142::double precision, 111.8452::double precision)
  ) as seed(name, kind, address, lat, lng)
 where not exists (select 1 from public.facilities);

select count(*) as facilities_loaded from public.facilities;
