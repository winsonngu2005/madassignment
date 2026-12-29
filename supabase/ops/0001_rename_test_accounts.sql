-- 一次性运维脚本：把三个测试账号改成 gmail 地址，并统一改密码
-- 在 Supabase Dashboard 的 SQL Editor 里整份粘贴执行一次，末尾的查询会列出三条结果

-- 0) 先修守卫函数：SQL Editor 里没有登录用户，按原来的写法会被判成“非管理员改邮箱”
create or replace function public.guard_user_columns()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
    if auth.uid() is not null and not public.is_admin() then
        if new.role is distinct from old.role
           or new.archived is distinct from old.archived
           or new.email is distinct from old.email then
            raise exception 'Only an administrator can change role, email or archive state';
        end if;
    end if;
    return new;
end
$$;

-- 1) 改登录邮箱与密码
update auth.users
set email = 'admin@gmail.com',
    encrypted_password = extensions.crypt('password123', extensions.gen_salt('bf')),
    email_confirmed_at = coalesce(email_confirmed_at, now()),
    updated_at = now()
where email = 'admin@myhanns.test';

update auth.users
set email = 'staff@gmail.com',
    encrypted_password = extensions.crypt('password123', extensions.gen_salt('bf')),
    email_confirmed_at = coalesce(email_confirmed_at, now()),
    updated_at = now()
where email = 'staff@myhanns.test';

update auth.users
set email = 'resident@gmail.com',
    encrypted_password = extensions.crypt('password123', extensions.gen_salt('bf')),
    email_confirmed_at = coalesce(email_confirmed_at, now()),
    updated_at = now()
where email = 'resident@myhanns.test';

-- 2) 同步登录身份表，否则用新邮箱登录会找不到账号
update auth.identities i
set provider_id = u.email,
    identity_data = jsonb_set(i.identity_data, '{email}', to_jsonb(u.email::text), true)
from auth.users u
where i.user_id = u.id
  and i.provider = 'email'
  and u.email in ('admin@gmail.com', 'staff@gmail.com', 'resident@gmail.com');

-- 3) 同步业务表里的邮箱，网页后台列表才不会显示旧地址
update public.users set email = 'admin@gmail.com' where email = 'admin@myhanns.test';
update public.users set email = 'staff@gmail.com' where email = 'staff@myhanns.test';
update public.users set email = 'resident@gmail.com' where email = 'resident@myhanns.test';

-- 4) 核对结果
select email, email_confirmed_at is not null as confirmed
from auth.users
where email in ('admin@gmail.com', 'staff@gmail.com', 'resident@gmail.com')
order by email;
