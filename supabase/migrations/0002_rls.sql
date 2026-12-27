-- MyHanns 的行级安全策略（RLS）
-- 依赖 0001 建好的表。核心思路：客户端拿登录令牌直接访问表，
-- 谁能看哪一行由这里的策略决定，不再依赖 PHP 里的角色判断。

-- ---------- 辅助函数 ----------
-- security definer 是为了避免策略里查 users 表时触发自身的递归
create or replace function public.app_role()
returns public.user_role
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select role from public.users where id = auth.uid()
$$;

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select coalesce(public.app_role() = 'admin', false)
$$;

create or replace function public.is_staff()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select coalesce(public.app_role() = 'staff', false)
$$;

-- 工单可见性：居民看自己的，技工看池子和指给自己的，管理员看全部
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
            t.status = 'pending'
            or t.assignee_id = auth.uid()
            or t.co_assignee_id = auth.uid()
        )
        else false
    end
$$;

-- 非管理员不能改别人的角色和归档状态
create or replace function public.guard_user_columns()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
    if not public.is_admin() then
        if new.role is distinct from old.role
           or new.archived is distinct from old.archived
           or new.email is distinct from old.email then
            raise exception 'Only an administrator can change role, email or archive state';
        end if;
    end if;
    return new;
end
$$;

drop trigger if exists users_guard_columns on public.users;
create trigger users_guard_columns
    before update on public.users
    for each row execute function public.guard_user_columns();

-- ---------- 开启 RLS ----------
alter table public.users         enable row level security;
alter table public.categories    enable row level security;
alter table public.tickets       enable row level security;
alter table public.media         enable row level security;
alter table public.events        enable row level security;
alter table public.inbox         enable row level security;
alter table public.posts         enable row level security;
alter table public.reactions     enable row level security;
alter table public.submissions   enable row level security;
alter table public.change_signal enable row level security;
alter table public.push_devices  enable row level security;
alter table public.attempts      enable row level security;

-- ---------- users ----------
drop policy if exists users_read on public.users;
create policy users_read on public.users
    for select to authenticated
    using (id = auth.uid() or public.is_admin() or public.is_staff());

drop policy if exists users_insert_self on public.users;
create policy users_insert_self on public.users
    for insert to authenticated
    with check (id = auth.uid() and role = 'resident');

drop policy if exists users_update_self on public.users;
create policy users_update_self on public.users
    for update to authenticated
    using (id = auth.uid() or public.is_admin())
    with check (id = auth.uid() or public.is_admin());

-- ---------- categories ----------
drop policy if exists categories_read on public.categories;
create policy categories_read on public.categories
    for select to anon, authenticated
    using (true);

drop policy if exists categories_admin_write on public.categories;
create policy categories_admin_write on public.categories
    for all to authenticated
    using (public.is_admin())
    with check (public.is_admin());

-- ---------- tickets ----------
drop policy if exists tickets_read on public.tickets;
create policy tickets_read on public.tickets
    for select to authenticated
    using (public.can_see_ticket(tickets));

drop policy if exists tickets_resident_insert on public.tickets;
create policy tickets_resident_insert on public.tickets
    for insert to authenticated
    with check (resident_id = auth.uid() and public.app_role() = 'resident');

drop policy if exists tickets_resident_update on public.tickets;
create policy tickets_resident_update on public.tickets
    for update to authenticated
    using (resident_id = auth.uid() and status = 'pending')
    with check (resident_id = auth.uid());

drop policy if exists tickets_staff_update on public.tickets;
create policy tickets_staff_update on public.tickets
    for update to authenticated
    using (
        public.is_staff()
        and (assignee_id = auth.uid() or co_assignee_id = auth.uid())
    )
    with check (public.is_staff());

drop policy if exists tickets_admin_all on public.tickets;
create policy tickets_admin_all on public.tickets
    for all to authenticated
    using (public.is_admin())
    with check (public.is_admin());

-- ---------- media ----------
drop policy if exists media_read on public.media;
create policy media_read on public.media
    for select to authenticated
    using (exists (
        select 1 from public.tickets t
        where t.id = media.ticket_id and public.can_see_ticket(t)
    ));

drop policy if exists media_insert on public.media;
create policy media_insert on public.media
    for insert to authenticated
    with check (exists (
        select 1 from public.tickets t
        where t.id = media.ticket_id and public.can_see_ticket(t)
    ));

-- ---------- events ----------
drop policy if exists events_read on public.events;
create policy events_read on public.events
    for select to authenticated
    using (exists (
        select 1 from public.tickets t
        where t.id = events.ticket_id and public.can_see_ticket(t)
    ));

-- ---------- inbox ----------
drop policy if exists inbox_self on public.inbox;
create policy inbox_self on public.inbox
    for select to authenticated
    using (user_id = auth.uid());

drop policy if exists inbox_mark_seen on public.inbox;
create policy inbox_mark_seen on public.inbox
    for update to authenticated
    using (user_id = auth.uid())
    with check (user_id = auth.uid());

-- ---------- posts ----------
drop policy if exists posts_read on public.posts;
create policy posts_read on public.posts
    for select to authenticated
    using (hidden = false or author = auth.uid() or public.is_admin());

drop policy if exists posts_insert_self on public.posts;
create policy posts_insert_self on public.posts
    for insert to authenticated
    with check (author = auth.uid() and hidden = false);

drop policy if exists posts_update_self on public.posts;
create policy posts_update_self on public.posts
    for update to authenticated
    using (author = auth.uid() or public.is_admin())
    with check (author = auth.uid() or public.is_admin());

-- ---------- reactions ----------
drop policy if exists reactions_read on public.reactions;
create policy reactions_read on public.reactions
    for select to authenticated
    using (true);

drop policy if exists reactions_write_self on public.reactions;
create policy reactions_write_self on public.reactions
    for insert to authenticated
    with check (user_id = auth.uid());

drop policy if exists reactions_update_self on public.reactions;
create policy reactions_update_self on public.reactions
    for update to authenticated
    using (user_id = auth.uid())
    with check (user_id = auth.uid());

-- ---------- submissions ----------
drop policy if exists submissions_self on public.submissions;
create policy submissions_self on public.submissions
    for select to authenticated
    using (user_id = auth.uid());

drop policy if exists submissions_insert_self on public.submissions;
create policy submissions_insert_self on public.submissions
    for insert to authenticated
    with check (user_id = auth.uid());

-- ---------- change_signal ----------
drop policy if exists change_signal_read on public.change_signal;
create policy change_signal_read on public.change_signal
    for select to anon, authenticated
    using (true);

-- ---------- push_devices ----------
drop policy if exists push_devices_self on public.push_devices;
create policy push_devices_self on public.push_devices
    for all to authenticated
    using (user_id = auth.uid())
    with check (user_id = auth.uid());

-- ---------- attempts ----------
-- 不开放给客户端，只允许服务角色写入（限流在边缘函数里做）

-- ---------- 存储桶 ----------
insert into storage.buckets (id, name, public)
values ('tickets', 'tickets', false)
on conflict (id) do nothing;

drop policy if exists ticket_photos_read on storage.objects;
create policy ticket_photos_read on storage.objects
    for select to authenticated
    using (bucket_id = 'tickets');

drop policy if exists ticket_photos_write on storage.objects;
create policy ticket_photos_write on storage.objects
    for insert to authenticated
    with check (bucket_id = 'tickets');
