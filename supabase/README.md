# MyHanns 迁到 Supabase

这个目录放的是迁移到 Supabase 的数据库层，以及客户端换掉传输层之后的说明。

## 数据库迁移

| 文件 | 作用 |
|---|---|
| `migrations/0001_schema.sql` | 十二张业务表的 PostgreSQL 版本，含索引和基础授权 |
| `migrations/0002_rls.sql` | 行级安全策略、三个辅助函数、一个列保护触发器、照片存储桶 |
| `migrations/0003_functions.sql` | 业务函数：提交报修、接单、开工、完工、确认或返工、评分、取消、拒单、派工、退回队列，以及发帖和举报 |
| `migrations/0004_seed.sql` | 八个工单分类的初始数据 |
| `migrations/0005_client_api.sql` | 客户端专用读取接口：工单列表、分类目录、公告与论坛、站内消息、版本号、改资料、推送设备、后台统计 |
| `migrations/0006_bundle_fix.sql` | 补齐工单详情的时间线与完工照片 |
| `migrations/0007_admin_api.sql` | 网页后台的账号、申请、社区审核和工单管理接口 |
| `migrations/0008_statistics_fix.sql` | 补齐后台统计所需的平均处理时长和地图点位 |
| `migrations/0009_guard_service_context.sql` | 调整账号字段保护规则，支持服务端维护操作 |
| `migrations/0010_facilities.sql` | 创建 `public.facilities` 和 `nearby_facilities` 查询函数，并写入八笔初始设施资料 |

`migrations/` 下的文件按编号顺序执行。`ops/` 下是单独的维护脚本，应按具体维护任务执行。

## 执行顺序

第一步，注册 supabase.com，可以用 GitHub 登录，不用绑卡。新建项目时区域手动选 Southeast Asia (Singapore)，数据库密码自己设一个记下来。

第二步，项目建好后进 Settings 里的 API 页，抄两个值：Project URL 和 publishable key。

第三步，在 SQL Editor 中逐个执行迁移文件。新项目从 `0001` 执行到 `0010`。已有项目按编号补齐尚未执行的迁移。例如，已执行到 `0008` 的项目只需接着执行 `0009` 和 `0010`。`0010` 执行成功时会返回设施数量，新建项目应显示 `8`。

第四步，进 Authentication 的 Providers，把 Email 的 Confirm email 关掉，测试时注册完直接能登录。

## 相对原库改了什么

| 原表 | 现在的样子 | 为什么 |
|---|---|---|
| users | id 改成 uuid，直接引用 auth.users，删掉 password_hash | 密码和令牌交给 Supabase Auth，不用自己维护会话 |
| sessions | 删除 | 登录态由 Auth 的 JWT 承担 |
| attempts | 保留但不对客户端开放 | 只做限流审计 |
| media | 改成存 storage_path，不再存 JPEG 二进制 | 数据库只有 500 MB，照片放 Storage 的 1 GB 里 |
| push_devices | 从按会话摘要改挂到 user_id 上 | 没有自建会话了 |
| facilities | 由 `0010` 创建 `public.facilities` | 居民首页使用 `nearby_facilities` 按距离查询设施 |
| 其余表 | 字段基本原样，enum 和 json 用 PostgreSQL 原生类型 | 减少手工转换的出错面 |

工单的业务字段仍然集中放在 `tickets.details` 这个 jsonb 里，键名和 PHP 版本保持一致，包括 zone、priority、category_code、offered_staff_ids、work_tasks、requests、photo_urls、acceptance_status、rating。读取时由 `ticket_json` 把行和 details 拼平，客户端拿到的还是原来那种 `t['title']` 的形状。

## 业务函数怎么用

| 函数 | 参数 | 干什么 |
|---|---|---|
| `submit_report` | 分类、区域、优先级、标题、位置、描述、幂等键、照片路径数组、经纬度 | 居民报修，校验幂等键、生成工单号、按区域和职业自动派单给候选技工 |
| `ticket_bundle` | 工单 id | 读一张工单，带日志和评分 |
| `ticket_action` | 工单 id、动作名、补充数据 | 接单、开工、完工、确认、返工、评分、取消、拒单、派工、退回队列 |
| `list_tickets` | 可选的 scope | 当前用户能看的工单列表，新的在前 |
| `catalogue` | 无 | 分类、区域、职业三个下拉的数据 |
| `nearby_facilities` | 可选的 `p_lat`、`p_lng` 和 `p_limit` | 按距离返回设施。未传坐标时以社区中心为起点 |
| `feed` | 是否只要公告 | 公告或论坛列表，带点赞数和点赞状态 |
| `post_create` / `post_like` / `post_react` | 见函数签名 | 发帖、回复、点赞开关、举报 |
| `change_revision` | 无 | 版本号，客户端每三秒问一次，变了才刷新 |
| `update_me` / `push_device` | 见函数签名 | 改自己的资料、登记推送设备 |
| `admin_counts` / `statistics` | 无 | 后台首页数字和统计图数据 |

两个约定要记住。`ticket_action` 传 `version` 会做乐观锁校验，客户端读到旧数据会收到 Ticket changed，正确做法是刷新重试。错误信息直接显示给用户看，所以措辞都是能读懂的短句。

## 客户端改了什么

`lib/live/api.dart` 里的 `ResidentApi` 保留 `call('/tickets/12/accept')` 这样的调用方式，内部将路径映射到 Supabase 函数或表操作。登录使用 Supabase Auth，报修照片先上传到 Storage 的 `tickets` 桶，读取工单时通过带签名的临时地址访问照片。

`lib/main.dart` 启动时先初始化 Supabase。`pubspec.yaml` 加了 `supabase_flutter`。`lib/live/detail.dart` 的照片组件现在同时接受绝对地址和老式的相对路径。

验证附近设施时，用居民账号登录并打开首页。**Nearby facilities** 最多显示三个设施。点击 **Refresh** 可以更新定位。定位不可用或距离社区超过 25 公里时，列表和地图详情会注明距离从社区中心计算。

原来 `test` 目录下四个用 MockClient 打桩的 HTTP 测试是针对 PHP 接口写的，接口不存在了它们必然失败，已经移到 `test/obsolete_http_mocks` 并改名为 .txt 留档，不再参与分析和测试。以后要补测试，应该围绕 rpc 的返回形状写。

## 还没做的

PHP 里还有几个支线动作没有搬过来，调用时会明确报 Action not ported yet：技工申请协同、申请延长时限、管理员审批这两类申请、技工求援换手、管理员强制接受。

老数据还没导。旧库是 MySQL 格式，要转成 CSV 再导入，media 里那张照片要单独搬到 Storage。

推送也还没接上新链路。原来走 FCM 加 PHP 的 `bin/push.php`，现在没有 PHP 常驻进程了，要用 Edge Function 定时扫描 inbox 再发 FCM。

## 两个要提前处理的事

免费项目七天没有活动会被暂停。可以在 GitHub 仓库挂一个定时工作流，每三天请求一次 `change_revision`。

免费层没有自动备份。每周手动导一次数据，或者用 Supabase CLI 定时导出。

## 安全提醒

publishable key 可以公开，它只代表匿名身份，真正的权限由 RLS 决定。secret key 绝对不能进仓库，也不能打进 APK，它能绕过所有策略。

照片桶 `tickets` 是私有的，客户端要拿图得先请求带签名的临时链接，不能直接把路径拼成公开网址。

## 网页后台怎么连过来

`admin/src/api/transport.ts` 是新的传输层，用 `@supabase/supabase-js` 把原来的 `/admin/*` 路径翻译成 rpc 调用，界面代码一行没改。

配置走环境变量，默认值已经写好：

```
VITE_SUPABASE_URL=https://vmufmhxlkzsnlqawizlk.supabase.co
VITE_SUPABASE_KEY=sb_publishable_l5Lma8tbeyqWBeWebUBKCw_ohowrH2f
```

复制 `.env.example` 成 `.env.local` 再跑 `npm run dev` 即可。

## 还没迁到云端的两块

1. 员工申请审批（co_worker、more_time、reassign、reject_review 的批准与驳回）还是返回 `Action not ported yet`，网页点这些按钮会提示 501。
2. 推送要靠 Edge Function，原来的 PHP 常驻进程已经没有了。
