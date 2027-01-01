-- List amenities within Hanns Residence. Existing facility records are kept
-- for reference and only records assigned to this site appear in the app.
alter table public.facilities add column if not exists site_code text;
create unique index if not exists facilities_site_name
    on public.facilities (site_code, name);

-- Amenities: CC.NG Architect, Borneo Architecture Journal, and local project listings.
-- https://www.borneoarchitecturejournal.com/built/hanns-residence
-- https://www.sarawakprojects.com/hanns-residence-sibu/
-- Each shared pin is the mapped Hanns Residence building, not a surveyed indoor location.
-- https://mapcarta.com/W1291990825
insert into public.facilities (site_code, name, kind, address, lat, lng)
select 'hanns-residence', amenity.name, amenity.kind,
       coalesce(amenity.address, 'Hanns Residence, Jalan Wong King Huo, Sibu'),
       2.28625, 111.84751
  from (values
    ( 1, 'Management Office',                  'office',     null),
    ( 2, 'Infinity Pool',                       'pool',       null),
    ( 3, 'Gym',                                 'gym',        null),
    ( 4, 'Children''s Playground',              'recreation', null),
    ( 5, 'Children''s Pool',                     'pool',       null),
    ( 6, 'Garden and Jogging Track',             'garden',     null),
    ( 7, 'Function Room',                       'hall',       null),
    ( 8, 'Sauna',                               'sauna',      null),
    ( 9, 'Sky Lounges',                          'lounge',     'Levels 9 and 11, Hanns Residence'),
    (10, 'Rooftop Gardens',                      'garden',     'Rooftops of Blocks A and B, Hanns Residence'),
    (11, 'Badminton Courts',                     'sports',     'Rooftop, Hanns Residence'),
    (12, 'Games Room',                          'games',      null)
  ) as amenity(display_order, name, kind, address)
 order by amenity.display_order
on conflict (site_code, name) do nothing;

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
        select case when p_lat is null or p_lng is null then 2.28625 else p_lat end as lat,
               case when p_lat is null or p_lng is null then 111.84751 else p_lng end as lng
    )
    select f.id,
           f.name,
           f.kind,
           f.address,
           f.lat,
           f.lng,
           2 * 6371000 * asin(sqrt(least(1.0,
               power(sin(radians(f.lat - o.lat) / 2), 2) +
               cos(radians(o.lat)) * cos(radians(f.lat)) *
               power(sin(radians(f.lng - o.lng) / 2), 2)
           ))) as distance_m
      from public.facilities f, origin o
     where f.site_code = 'hanns-residence'
     order by distance_m, f.id
     limit greatest(1, least(coalesce(p_limit, 5), 20))
$$;
