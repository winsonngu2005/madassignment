-- MyHanns 在 Supabase (PostgreSQL) 上的表结构
-- 对应原 MySQL 库 myhanns_local 的十四张表，按 Supabase Auth 做了三处改动：
--   1. users.id 改为 uuid，直接引用 auth.users(id)，不再自己存密码哈希和会话表
--   2. media 不再把 JPEG 存进数据库，改为存 Storage 里的对象路径
--   3. facilities 未迁移，原库里这张表没有对应迁移文件，代码也不读它
-- 执行顺序：先 0001，再 0002

create extension if not exists pgcrypto;

-- ---------- 枚举 ----------
do $$
begin
  if not exists (select 1 from pg_type where typname = 'user_role') then
    create type public.user_role as enum ('admin', 'staff', 'resident');
  end if;
  if not exists (select 1 from pg_type where typname = 'duty_status') then
    create type public.duty_status as enum ('on_duty', 'off_duty');
  end if;
  if not exists (select 1 from pg_type where typname = 'ticket_status') then
    create type public.ticket_status as enum ('pending', 'accepted', 'in_progress', 'completed', 'cancelled', 'rejected');
  end if;
end $$;

-- ---------- 用户 ----------
-- 密码、登录、令牌全部交给 Supabase Auth，本表只存业务属性
create table if not exists public.users (
    id            uuid primary key references auth.users (id) on delete cascade,
    role          public.user_role   not null,
    name          varchar(100)       not null,
    email         varchar(254)       not null unique,
    phone         varchar(25)        default '',
    archived      boolean            not null default false,
    alerts        boolean            not null default true,
    duty_status   public.duty_status not null default 'on_duty',
    zones         jsonb              not null default '[]'::jsonb,
    professions   jsonb              not null default '[]'::jsonb,
    created_at    timestamptz        not null default now()
);

-- ---------- 工单分类 ----------
create table if not exists public.categories (
    id          serial primary key,
    code        varchar(50) unique,
    name        varchar(80),
    sla_hours   int,
    profession  varchar(50)
);

-- ---------- 工单 ----------
create table if not exists public.tickets (
    id              bigserial primary key,
    resident_id     uuid                 not null references public.users (id),
    category_id     int                  not null references public.categories (id),
    ticket_no       varchar(40)          unique,
    status          public.ticket_status not null default 'pending',
    assignee_id     uuid                 references public.users (id),
    co_assignee_id  uuid                 references public.users (id),
    version         int                  not null default 1,
    details         jsonb                not null default '{}'::jsonb,
    review_due      timestamptz,
    removed         boolean              not null default false,
    created_at      timestamptz          not null default now()
);

create index if not exists tickets_status_due  on public.tickets (status, review_due);
create index if not exists tickets_resident    on public.tickets (resident_id, id);
create index if not exists tickets_assignee    on public.tickets (assignee_id);
create index if not exists tickets_co_assignee on public.tickets (co_assignee_id);
create index if not exists tickets_category    on public.tickets (category_id);

-- ---------- 工单照片 ----------
-- storage_path 形如 2026/12/<uuid>.jpg，实体在 Storage 的 tickets 桶里
create table if not exists public.media (
    id            bigserial primary key,
    ticket_id     bigint      not null references public.tickets (id) on delete cascade,
    storage_path  text        not null,
    mime          text        not null default 'image/jpeg',
    created_at    timestamptz not null default now()
);

create index if not exists media_ticket on public.media (ticket_id);

-- ---------- 状态流转日志 ----------
create table if not exists public.events (
    id          bigserial primary key,
    ticket_id   bigint      not null references public.tickets (id) on delete cascade,
    actor_id    uuid        references public.users (id),
    details     jsonb       not null default '{}'::jsonb,
    created_at  timestamptz not null default now()
);

create index if not exists events_ticket on public.events (ticket_id);
create index if not exists events_actor  on public.events (actor_id);

-- ---------- 站内消息 ----------
create table if not exists public.inbox (
    id          bigserial primary key,
    user_id     uuid        not null references public.users (id) on delete cascade,
    message     varchar(255),
    ticket_id   bigint      references public.tickets (id) on delete set null,
    seen        boolean     not null default false,
    created_at  timestamptz not null default now()
);

create index if not exists inbox_user on public.inbox (user_id, id);

-- ---------- 社区论坛 ----------
create table if not exists public.posts (
    id            bigserial primary key,
    author        uuid          not null references public.users (id),
    topic         varchar(40),
    title         varchar(140),
    body          text          not null,
    parent        bigint        references public.posts (id),
    hidden        boolean       not null default false,
    moderator     uuid          references public.users (id),
    reason        varchar(500),
    moderated_at  timestamptz,
    created_at    timestamptz   not null default now()
);

create index if not exists posts_author on public.posts (author);
create index if not exists posts_parent on public.posts (parent);

create table if not exists public.reactions (
    post_id             bigint      not null references public.posts (id) on delete cascade,
    user_id             uuid        not null references public.users (id) on delete cascade,
    liked               boolean     not null default false,
    flagged             boolean     not null default false,
    report_category     varchar(32),
    report_description  varchar(500),
    primary key (post_id, user_id)
);

create index if not exists reactions_user on public.reactions (user_id);

-- ---------- 幂等提交 ----------
create table if not exists public.submissions (
    user_id      uuid        not null references public.users (id) on delete cascade,
    nonce        varchar(80) not null,
    fingerprint  char(64),
    ticket_id    bigint      references public.tickets (id) on delete set null,
    created_at   timestamptz not null default now(),
    primary key (user_id, nonce)
);

create index if not exists submissions_ticket on public.submissions (ticket_id);

-- ---------- 版本信号 ----------
-- 客户端原来靠轮询这张表判断数据有没有变，换成实时订阅后仅保留兼容
create table if not exists public.change_signal (
    id        smallint  primary key,
    revision  char(32)  not null
);

insert into public.change_signal (id, revision)
values (1, md5(now()::text))
on conflict (id) do nothing;

-- ---------- 推送设备 ----------
-- 原表按会话摘要挂设备，改成按用户挂
create table if not exists public.push_devices (
    fid            varchar(255) primary key,
    user_id        uuid         not null references public.users (id) on delete cascade,
    last_inbox_id  bigint       not null default 0,
    retry_after    timestamptz,
    created_at     timestamptz  not null default now()
);

create index if not exists push_devices_user on public.push_devices (user_id);

-- ---------- 登录尝试记录 ----------
-- 限流用，Auth 已经有一层，这张表保留做审计
create table if not exists public.attempts (
    client   char(64),
    created  timestamptz not null default now()
);

create index if not exists attempts_client on public.attempts (client, created);

-- ---------- 权限 ----------
-- RLS 只在授权过的角色上生效，PostgREST 需要显式授权
grant usage on schema public to anon, authenticated;

grant select on public.categories, public.change_signal to anon;

grant select, insert, update, delete on
    public.users, public.categories, public.tickets, public.media, public.events,
    public.inbox, public.posts, public.reactions, public.submissions,
    public.change_signal, public.push_devices, public.attempts
to authenticated;

grant usage, select on all sequences in schema public to authenticated;
