-- 0009：让守卫函数在服务端上下文放行
-- SQL Editor 和 service_role 调用时没有登录用户，auth.uid() 为空。
-- 原来写成 not is_admin() 就直接拦，导致后台脚本无法改邮箱、角色、归档。
-- 改成：只有存在登录用户且不是管理员时才拦。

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
