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
| `migrations/0010_facilities.sql` | 提供居民 App 的附近设施查询 |
| `migrations/0011_account_management.sql` | 保护公开注册的角色，登录邮箱变更时同步业务档案 |
| `migrations/0012_ticket_workflows.sql` | 接通技工申请、管理员审批、派单、交接和完工后的自动确认 |
| `migrations/0013_staff_directory.sql` | 员工可读取同事的工作区域、专业和在岗状态，以便申请协助 |
| `migrations/0014_staff_self_duty.sql` | 员工可切换自己的在岗状态，管理员仍可管理员工的在岗状态 |
| `migrations/0015_rework_and_photo_access.sql` | 修复新旧返工工单，按工单权限限制照片读取，保护内部函数 |
| `migrations/0016_push_delivery.sql` | 管理推送设备绑定和发送队列，每分钟触发 Firebase 推送 |
| `migrations/0017_account_rework_and_push_receipts.sql` | 禁止停用账号报修，修复旧返工的指派状态，逐条记录推送结果 |
| `migrations/0018_ticket_permissions_and_android_push.sql` | 工单写入只走专用接口，保护居民联系方式，修复普通派单，登记新版 Android 的推送模式 |
| `migrations/0019_inbox_and_report_recovery.sql` | 统计全部未读通知，找回已经提交的报修，接单时保留管理员设定的截止时间 |
| `migrations/0020_notice_permissions_inbox_paging_and_force_accept.sql` | 公告发布限管理员，支持查阅旧通知，管理员代接单时补齐默认截止时间 |
| `migrations/0021_session_revocation_rework_and_notifications.sql` | 撤销停用账号的登录会话，保留返工工序，发布公告时生成居民通知 |
| `migrations/0022_pool_extension_and_read_sync.sql` | 清除公共池工单的旧协作员工，提交和批准延期时校验新截止时间 |
| `migrations/0023_hanns_residence_facilities.sql` | 附近设施只显示 Hanns Residence 的社区内设施，并使用小区的近似地图点位 |

`migrations/` 下的文件按编号顺序执行。`ops/` 下是单独的维护脚本，应按具体维护任务执行。

## 执行顺序

第一步，注册 supabase.com，可以用 GitHub 登录，不用绑卡。新建项目时区域手动选 Southeast Asia (Singapore)，数据库密码自己设一个记下来。

第二步，项目建好后进 Settings 里的 API 页，抄两个值：Project URL 和 publishable key。

第三步，在 SQL Editor 中按编号执行迁移，最新是 `0023`。已有项目应先发布新版网页，再执行 `0015`，以便员工的完工照片使用新的上传路径。发布新版居民 App 前需执行 `0023`。`0012` 每分钟检查已满 48 小时的待验收工单。应用 `0016` 和 `0017` 并完成后台推送设置后，系统会逐条发送和记录通知。

第四步，进 Authentication 的 Providers，把 Email 的 Confirm email 关掉，测试时注册完直接能登录。

## 相对原库改了什么

| 原表 | 现在的样子 | 为什么 |
|---|---|---|
| users | id 改成 uuid，直接引用 auth.users，删掉 password_hash | 密码和令牌交给 Supabase Auth，不用自己维护会话 |
| sessions | 删除 | 登录态由 Auth 的 JWT 承担 |
| attempts | 保留但不对客户端开放 | 只做限流审计 |
| media | 改成存 storage_path，不再存 JPEG 二进制 | 数据库只有 500 MB，照片放 Storage 的 1 GB 里 |
| push_devices | 从按会话摘要改挂到 user_id 上 | 没有自建会话了 |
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
| `feed` | 是否只要公告 | 公告或论坛列表，带点赞数和点赞状态 |
| `post_create` / `post_like` / `post_react` | 见函数签名 | 发帖、回复、点赞开关、举报 |
| `change_revision` | 无 | 版本号，客户端每三秒问一次，变了才刷新 |
| `update_me` / `push_device` | 见函数签名 | 改自己的资料、登记推送设备 |
| `admin_counts` / `statistics` | 无 | 后台首页数字和统计图数据 |

两个约定要记住。`ticket_action` 传 `version` 会做乐观锁校验，客户端读到旧数据会收到 Ticket changed，正确做法是刷新重试。错误信息直接显示给用户看，所以措辞都是能读懂的短句。

## 客户端改了什么

`lib/live/api.dart` 里的 `ResidentApi` 保留 `call('/tickets/12/accept')` 这样的调用方式，内部将路径映射到 Supabase 函数或表操作。登录使用 Supabase Auth，报修照片先上传到 Storage 的 `tickets` 桶，读取工单时通过带签名的临时地址访问照片。

`lib/main.dart` 启动时先初始化 Supabase。`pubspec.yaml` 加了 `supabase_flutter`。`lib/live/detail.dart` 的照片组件现在同时接受绝对地址和老式的相对路径。

原来 `test` 目录下四个用 MockClient 打桩的 HTTP 测试是针对 PHP 接口写的，接口不存在了它们必然失败，已经移到 `test/obsolete_http_mocks` 并改名为 .txt 留档，不再参与分析和测试。以后要补测试，应该围绕 rpc 的返回形状写。

## 还没做的

老数据还没导。旧库是 MySQL 格式，要转成 CSV 再导入，media 里那张照片要单独搬到 Storage。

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

## 部署后台账号管理

应用 `0011` 后，在已链接到目标项目的仓库中运行 `supabase functions deploy admin-accounts`。函数在服务端验证管理员身份，使用 Supabase Auth 创建账号和修改登录邮箱。浏览器继续使用 publishable key。公开注册会创建居民；新环境的首位管理员由负责部署的人从受控后台设置。

## 部署后台推送

1. 在用于发布手机 App 的 Firebase 项目启用 FCM HTTP v1，并准备有发送权限的服务账号。把服务账号 JSON 存到 Supabase Edge Functions Secrets，名称为 `FIREBASE_SERVICE_ACCOUNT_JSON`。
2. 生成一个随机的调度密钥。在 Edge Functions Secrets 中设置 `MYHANNS_PUSH_SECRET`，并把同一个值存到 Supabase Vault，名称为 `myhanns_push_secret`。在 Vault 再添加 `myhanns_push_endpoint`，值为 `https://<project-ref>.supabase.co/functions/v1/push-dispatch`。密钥应留在 Supabase 的秘密管理界面中。
3. 应用 `0018` 后，在已链接到目标项目的仓库运行 `supabase functions deploy push-dispatch --no-verify-jwt`。这个函数由 Cron 调用，并在函数内部核对调度密钥。应用 `0016` 后，Cron 每分钟发起一次调度。Vault 中的两项配置齐全后才会发出请求。
4. 发布并安装新版 Android APK，确认构建包含同一 Firebase 项目的 `google-services.json`。用居民账号登录并允许通知。在 App 退到后台后，由后台账号更新一张测试工单。确认收到通知，点击后打开该工单，再检查退出登录后的推送设备绑定。测试离线推送时，让手机在后台断网，生成多条站内消息并等调度发送，再恢复手机网络。

App 在前台显示站内消息正文。系统后台通知使用通用文案，点击后可查看工单。若要在 iOS 发布推送，还需为该应用配置 `GoogleService-Info.plist`、Xcode 的 Push Notifications 权限和 Firebase 的 APNs 凭据。

新版 Android 登录并登记设备后，使用可逐条排队的 Firebase 数据消息，由 App 显示后台通知。旧版 Android 和 iOS 使用系统通知。如果设备收不到推送，重新打开 App 可同步站内收件箱。Firebase 离线队列容量有限，也可能乱序送达。
