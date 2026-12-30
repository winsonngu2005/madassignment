-- Public sign-ups create residents. Only trusted Auth app metadata can provision staff.
create or replace function public.on_auth_user_created()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
    insert into public.users (id, role, name, email, phone)
    values (
        new.id,
        case when new.raw_app_meta_data ->> 'myhanns_role' = 'staff'
             then 'staff'::public.user_role else 'resident'::public.user_role end,
        left(coalesce(nullif(new.raw_user_meta_data ->> 'name', ''), split_part(new.email, '@', 1)), 100),
        new.email,
        left(coalesce(new.raw_user_meta_data ->> 'phone', ''), 25)
    ) on conflict (id) do nothing;
    return new;
end
$$;

-- A profile's login email follows Auth, including changes made outside the dashboard.
create or replace function public.sync_auth_email_to_profile()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
    update public.users set email = new.email where id = new.id;
    perform public.bump_signal();
    return new;
end
$$;

drop trigger if exists sync_auth_email_to_profile on auth.users;
create trigger sync_auth_email_to_profile
    after update of email on auth.users
    for each row when (new.email is not null and old.email is distinct from new.email)
    execute function public.sync_auth_email_to_profile();

-- Guard legacy profile RPCs against one-sided email edits.
create or replace function public.require_auth_email_match()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
    if not exists (select 1 from auth.users where id = new.id and email = new.email) then
        raise exception 'Change the login email through Supabase Auth' using errcode = '23514';
    end if;
    return new;
end
$$;

drop trigger if exists require_auth_email_match on public.users;
create trigger require_auth_email_match
    before update of email on public.users
    for each row when (old.email is distinct from new.email)
    execute function public.require_auth_email_match();
