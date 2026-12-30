-- Staff may change only their own duty status. Administrators can manage staff duty.
create or replace function public.admin_duty(p_id uuid, p_status text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    actor public.users := public.me();
    updated_staff public.users;
begin
    if actor.archived or not (actor.role = 'admin' or (actor.role = 'staff' and p_id is not distinct from actor.id)) then
        raise exception 'You may only change your own duty status' using errcode = '42501';
    end if;

    if p_status is null or p_status not in ('on_duty', 'off_duty') then
        raise exception 'Choose On Duty or Off Duty' using errcode = '22023';
    end if;

    update public.users
       set duty_status = p_status::public.duty_status
     where id = p_id and role = 'staff'
    returning * into updated_staff;

    if not found then
        raise exception 'Staff not found' using errcode = 'P0002';
    end if;

    perform public.bump_signal();
    return public.user_json(updated_staff);
end
$$;

revoke execute on function public.admin_duty(uuid, text) from public, anon;
grant execute on function public.admin_duty(uuid, text) to authenticated;
