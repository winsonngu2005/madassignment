<p align="center">
  <img src="admin/public/images/myhanns-heart.png" width="92" alt="MyHanns logo">
</p>

# MyHanns

**Community maintenance reporting for residents, workers and administrators.** A resident reports a broken light from their phone. A worker claims the job and uploads a repair photo. The resident reviews the result, and an administrator can follow the same ticket from submission to rating.

[Quick start](#quick-start) · [Build the APK](#build-the-android-apk) · [Demo](#follow-a-ticket) · [Architecture](#architecture) · [Database](#database) · [Tests](#verification)

**Status** · Ready for a local Android and web demo. See the [end-to-end review](plan/REVIEW.md) for tested workflows and remaining release work.

## Who uses MyHanns?

| Role | What they can do | Local sign-in |
| --- | --- | --- |
| Resident · Flutter app | Report issues with photos, GPS and a map pin, track repairs, request rework, rate results, read notices and join forum discussions. | `resident@gmail.com` |
| Worker · Web dashboard | Set duty status, claim work, request help or more time, and upload completion evidence. | `staff@gmail.com` |
| Admin · Web dashboard | Assign work, decide requests, manage workers and residents, moderate posts and track overdue jobs, repair times and ratings. | `admin@gmail.com` |

## Quick start

Use **PowerShell 7 on Windows** with XAMPP (PHP 8.2 and MariaDB), Node.js 20+, Flutter and the Android SDK. Open each terminal in the **repository root**, where `pubspec.yaml` is located.

### 1. Start the local backend

Start **MySQL** in XAMPP. In terminal 1, run these commands. At the prompt, enter `password123` for a disposable demo or pick your own password of 10–72 bytes.

```powershell
$env:INITIAL_PASSWORD = Read-Host 'Local demo password' -MaskInput
./backend/bin/local.ps1
```

The [startup script](backend/bin/local.ps1) creates the `myhanns_local` database, applies migrations, adds the three accounts above and starts PHP. All new demo accounts use the password you entered.

**Check:** Open [API health](http://127.0.0.1:8129/api/v1/health). Look for `"ready":true`. Keep this terminal open.

**Next time:** Start MySQL and run only `./backend/bin/local.ps1`. Existing passwords stay the same.

### 2. Start the dashboard

In terminal 2, run the following. You can skip `npm.cmd ci` on later runs unless dependencies change.

```powershell
Set-Location admin
npm.cmd ci
npm.cmd run dev -- --host 127.0.0.1
```

Open the URL Vite prints, usually [127.0.0.1:5173](http://127.0.0.1:5173). Sign in as admin or worker. Vite forwards API requests to the local backend.

### 3. Connect the resident app

In terminal 3, run `flutter.bat pub get`. Choose **one** way to run the app.

- **Android emulator** — Start the emulator and run `flutter.bat run`. The app uses `http://10.0.2.2:8129` to reach your PC.
- **Android phone** — Follow the USB steps below to install a debug APK.

## Build the Android APK

With the backend running, enable **USB debugging** on your Android phone. Connect it to your PC, accept the authorization prompt and close any running emulators. Run these commands from the project root.

```powershell
adb devices
adb reverse tcp:8129 tcp:8129
flutter.bat build apk --debug --dart-define=API_ORIGIN=http://127.0.0.1:8129
adb install -r -t build/app/outputs/flutter-apk/app-debug.apk
```

Open **MyHanns** on the phone and sign in as `resident@gmail.com`. The APK uses USB to reach the PC's backend. Keep MySQL, PHP and the cable connected. After reconnecting, repeat `adb reverse tcp:8129 tcp:8129`. You only need to rebuild when the code or API address changes.

<details>
<summary>Having trouble connecting?</summary>

- **API health fails** — Check MySQL and the PHP terminal. The script assumes `C:\xampp`, port `3306` and user `root`. Override with `-Xampp`, `-Port` or `-User`. If MySQL has a password, set `$env:DB_PASSWORD` before starting the script.
- **Phone missing** — Run `adb devices`. The phone should show `device`. For `unauthorized`, unlock it and accept the prompt. If `adb` is missing, add Android SDK `platform-tools` to PATH.
- **Phone cannot sign in** — Repeat the reverse command and open `http://127.0.0.1:8129/api/v1/health` in the phone browser. If it works, check the resident account and the password chosen on first run.
- **Dashboard cannot see the report** — Exit Sandbox, leave `VITE_USE_MOCK` unset and restart Vite if you changed the setting.

</details>

## Follow a ticket

Use separate browser profiles for worker and admin so both can stay signed in.

1. **Resident** — Tap **Report**, choose **Lighting** in **Zone A**, enter “Lobby entrance” as the location and submit. Copy the ticket number from **My reports**.
2. **Worker** — Find that number in **Available to take**, accept and start work. The system offers jobs to on-duty workers by zone and profession. The first successful claim gets the job. Admins can also assign work manually.
3. **Worker** — Use **Request Assistance** for specialist support or a co-worker if needed. Add a completion note and photo, then mark the job completed.
4. **Resident** — Review the photo, confirm and rate the repair, or request rework. The bell opens Inbox and the avatar opens profile settings and sign-out.
5. **Admin** — Open the same ticket to review its timeline and check the dashboard totals.

### Present without changing live records

Choose **Enter Sandbox** on the admin dashboard. In the purple workspace, use **Demo setup** to create sample reports and **Reset demo** to restore the examples. Select **Exit Sandbox** to return to connected data.

Sandbox data stays in that browser. Use the connected mode above to show phone and dashboard updates together. For a dashboard-only demo without PHP, set `$env:VITE_USE_MOCK = 'true'` before starting Vite and sign in with `admin@gmail.com` and `password123`.

## Architecture

```mermaid
flowchart LR
    R["Resident app<br/>Flutter and Dart"] -->|Bearer token| API["PHP 8.2 API<br/>/api/v1"]
    W["Worker dashboard<br/>React and TypeScript"] -->|Session cookie| API
    A["Admin dashboard<br/>React and TypeScript"] -->|Session cookie| API
    API -->|PDO and transactions| DB[("MariaDB")]
    J["Scheduled PHP jobs"] --> DB
    A -.->|Sandbox mode| S["Demo data in browser storage"]
```

- **Mobile** — [lib/main.dart](lib/main.dart) starts the [live Flutter app](lib/live/). The [API client](lib/live/api.dart) handles sessions and report uploads. The APK needs a reachable backend.
- **Web** — [React routes](admin/src/App.tsx) select admin and worker screens. [Vite](admin/vite.config.ts) proxies local API requests. [The API layer](admin/src/api/) separates the PHP client from browser demo data. Charts use ECharts.
- **Backend** — [index.php](backend/public/index.php) authenticates requests and dispatches them to [accounts](backend/src/users.php), [tickets and media](backend/src/tickets.php), [workflow decisions](backend/src/workflow.php) and [community features](backend/src/community.php). The API checks permissions before returning private data.
- **Updates** — Visible clients check `GET /api/v1/changes` about every three seconds. When the revision changes, they reload relevant data. Dashboard pages defer refreshes during edits and confirmation dialogs. Residents can also pull down to refresh.

## Database

The local helper creates `myhanns_local` using the [backend database migrations](backend/migrations/). Start with an empty database. The root `backend_workflow_migration.sql` belongs to an earlier prototype and is incompatible with these migrations.

| Tables | What they store |
| --- | --- |
| `users`, `sessions`, `attempts` | Resident, worker and admin accounts, password hashes, duty status, coverage, session digests and sign-in attempts. The worker role is stored as `staff`. |
| `categories`, `tickets` | Eight service categories, target hours and required professions. Each ticket links a resident and category to its assigned workers. The versioned row includes JSON for offers, tasks, requests and ratings. |
| `events`, `media` | Timeline entries and private image data linked by ticket ID. Images are stored in MariaDB as binary data. |
| `submissions` | A resident's submission key and report fingerprint let a retry return the same ticket without creating a duplicate. |
| `posts`, `reactions`, `inbox` | Announcements, discussions, replies, moderation decisions, likes, flags and per-user messages. |
| `change_signal` | A revision identifier that clients use to detect changes. |

The API locks the ticket row during competing updates. If two workers try to claim one ticket at the same time, one succeeds and the other receives HTTP `409`. The [claim test](backend/tests/claim.mjs) exercises this with two PHP processes.

## Verification

Run the app tests and dashboard build from the repository root after setup.

```powershell
flutter.bat test test/widget_test.dart test/resident_flow_test.dart
npm.cmd --prefix admin run build
```

### 离线与手机通知

- 先连网登录一次。开启飞行模式，在 App 里填好工单，点提交。工单会出现在 **My reports** 的待同步列表。恢复网络并打开 **My reports**，App 会自动重传，也可以点 **Retry**。
- Android 后台推送需要 Firebase。用包名 `com.uts.communityservice.community_service_app` 注册 Android App，把 `google-services.json` 放进 `android/app/` 后重新打包。
- 更新数据库后，在项目根目录运行 `composer --working-dir=backend install`。给推送进程设置与后端相同的数据库环境变量、`FCM_PROJECT_ID` 和 `GOOGLE_APPLICATION_CREDENTIALS`，再每分钟运行一次 `php backend/bin/push.php`。Firebase 服务账号文件放在仓库外。

<details>
<summary>Optional · Test the API and competing worker claims</summary>

These tests create users, reports and posts. Create an empty disposable database named `myhanns_test`. In **each** of three PowerShell terminals, set the same database configuration. Set `DB_PASSWORD` if required.

```powershell
$env:APP_ENV = 'local'
$env:DB_DSN = 'mysql:host=127.0.0.1;port=3306;dbname=myhanns_test;charset=utf8mb4'
$env:DB_USER = 'root'
```

In the test terminal, prepare the database once.

```powershell
$env:INITIAL_PASSWORD = Read-Host 'Test password (10–72 bytes)' -MaskInput
C:/xampp/php/php.exe backend/bin/console.php migrate
C:/xampp/php/php.exe backend/bin/console.php admin manager@example.test Manager
```

Run one server command in each of the other two terminals.

```powershell
C:/xampp/php/php.exe -d extension=gd -S 127.0.0.1:18129 -t backend/public backend/public/index.php
C:/xampp/php/php.exe -d extension=gd -S 127.0.0.1:18130 -t backend/public backend/public/index.php
```

Back in the test terminal, run the checks. The live Flutter test requires this exact test origin.

```powershell
node backend/tests/workflow.mjs
node backend/tests/claim.mjs
flutter.bat test --dart-define=API_ORIGIN=http://127.0.0.1:18129
Remove-Item Env:INITIAL_PASSWORD
```

</details>

<details>
<summary>Maintainers · Scheduled jobs, accounts and deployment</summary>

Set `DB_DSN`, `DB_USER` and `DB_PASSWORD` for the intended database in the shell running [console.php](backend/bin/console.php). The local server's variables apply only to its own terminal.

- **Maintenance** — Schedule `php backend/bin/console.php jobs` every minute to clear expired sessions and old login attempts and confirm repairs awaiting review for 48 hours. Local startup does not install a scheduler.
- **Accounts** — Set `INITIAL_PASSWORD` temporarily. Use `php backend/bin/console.php admin EMAIL NAME` to create an admin or `php backend/bin/console.php reset-password EMAIL` after verifying identity. Resetting revokes existing sessions. Clear the variable afterward.
- **Hosting** — Serve only `backend/public` as the API document root. Route `/api/v1/*` to `index.php` on the dashboard origin. Enable PDO MySQL, GD and mbstring. Allow 5 MB per file and 20 MB per request. Use dedicated database credentials and keep secrets outside the public directory.
- **Backups** — Include private photos with `mysqldump --single-transaction --hex-blob`. Test restoration in a separate empty database.
- **Release** — Use HTTPS and set `API_ORIGIN` to the host without a trailing slash or `/api/v1`. Before enabling `ALLOW_REGISTRATION=1` outside local development, decide how to verify residency. Release signing, hosting and further device testing remain open.

</details>

## Further reading

[Project plan](plan/README.md) · [Design guide](plan/DESIGN.md) · [Test plan](plan/08-testing.md) · [End-to-end results](plan/REVIEW.md) · [Release checklist](plan/09-release.md)
