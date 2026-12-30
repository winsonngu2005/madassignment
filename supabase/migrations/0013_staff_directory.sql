-- Active workers can read the coverage fields needed to find a colleague.
create or replace function public.staff_directory()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
    actor public.users := public.me();
begin
    if actor.archived or actor.role not in ('staff', 'admin') then
        raise exception 'The staff directory is only available to active staff and administrators'
            using errcode = '42501';
    end if;

    if actor.role = 'admin' then
        return public.admin_staff(false);
    end if;

    return coalesce((
        select jsonb_agg(jsonb_build_object(
            'id', colleague.id,
            'name', colleague.name,
            'role', colleague.role,
            'email', '',
            'zones', colleague.zones,
            'professions', colleague.professions,
            'duty_status', colleague.duty_status
        ) order by colleague.name, colleague.id)
        from public.users colleague
        where colleague.role = 'staff' and not colleague.archived
    ), '[]'::jsonb);
end
$$;

revoke execute on function public.staff_directory() from public, anon;
grant execute on function public.staff_directory() to authenticated;
