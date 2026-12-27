-- MyHanns 的初始数据：八个工单分类
-- 数据取自组里导出的 myhanns_local.sql，名字和 SLA 都照原样，
-- 这样网页和 App 的下拉、派工时的职业匹配都和以前一致。
-- 重复执行安全，已存在的 code 会更新而不是报错。

insert into public.categories (code, name, sla_hours, profession) values
    ('lighting',                 'Lighting',                     48, 'electrician'),
    ('garbage',                  'Garbage Collection',           24, 'sanitation'),
    ('facility',                 'Public Facility',              72, 'maintenance'),
    ('noise',                    'Noise Disturbance',            48, 'noise_control'),
    ('leak_plumbing_electrical', 'Leak / Plumbing & Electrical', 48, 'plumbing_electrical_repair'),
    ('cleaning',                 'Cleaning',                     24, 'cleaner'),
    ('masonry',                  'Masonry / Odd-job',            72, 'masonry_odd_job'),
    ('others',                   'Others',                       48, null)
on conflict (code) do update
    set name = excluded.name,
        sla_hours = excluded.sla_hours,
        profession = excluded.profession;

-- 分类要在未登录状态下也能读，0001 已经给了 anon 的 select 权限，这里确认一下
grant select on public.categories to anon, authenticated;
