<p align="center">
  <img src="admin/public/images/myhanns-heart.png" width="92" alt="MyHanns logo">
</p>

# MyHanns

**Community maintenance reporting for residents, workers and administrators.** A resident reports a broken light from their phone. A worker claims the job and uploads a repair photo. The resident reviews the result, and an administrator can follow the same ticket from submission to rating.

[Quick start](#quick-start) · [Build the APK](#build-the-android-apk) · [Demo](#follow-a-ticket) · [Architecture](#architecture) · [Database](#database) · [Tests](#verification)

## Who uses MyHanns?

| Role | What they can do |
| --- | --- |
| Resident · Flutter app | Report issues with photos, GPS and a map pin, track repairs, request rework, rate results, read notices and join forum discussions. |
| Worker · Web dashboard | Set duty status, claim work and upload completion evidence. |
| Admin · Web dashboard | Assign work, manage workers and residents, moderate posts and track overdue jobs, repair times and ratings. |

## Quick start

### Open the project

Open the **repository root**, the folder containing `pubspec.yaml`, in your editor. In VS Code, run `code .` from that folder. In Android Studio, choose **File → Open** and select the same folder.

Run the commands below in PowerShell from the repository root. The resident app requires Flutter 3.47 or later with Dart 3.13.5 or later and the Android SDK. The dashboard dependencies require Node.js 22 or later.

Both clients connect directly to the hosted Supabase project configured in the source. You can start either client independently. For a separate Supabase project, see [Database setup](#database).

### Run the resident app on Android

In Android Studio, open **Device Manager** and start an Android emulator. Run the following in a new terminal from the repository root.

```powershell
flutter.bat pub get
flutter.bat run
```

Sign in with a resident account for the configured Supabase project or register in the app. If prompted, confirm your email before signing in. To use a physical Android device, see [Build the Android APK](#build-the-android-apk).

### Run the admin and worker dashboard

In a new terminal from the repository root, install the dashboard dependencies and start Vite. Repeat `npm.cmd --prefix admin ci` when the dependencies change.

```powershell
npm.cmd --prefix admin ci
npm.cmd --prefix admin run dev -- --host 127.0.0.1
```

Open the URL Vite prints, usually [127.0.0.1:5173](http://127.0.0.1:5173). Sign in with an admin or worker account for the configured Supabase project. For a demo with sample data, use [dashboard mock mode](#present-with-sample-data).

## Build the Android APK

To build and install the debug APK over USB, enable **USB debugging** on your Android phone. Connect it to your PC, accept the authorization prompt and close any running emulators. Run these commands from the project root.

```powershell
adb devices
flutter.bat pub get
flutter.bat build apk --debug
adb install -r -t build/app/outputs/flutter-apk/app-debug.apk
```

If `adb` is missing, add the Android SDK `platform-tools` folder to `PATH`. After installing, open **MyHanns** and sign in with a resident account. The phone connects to Supabase over Wi-Fi or mobile data.

## Follow a ticket

Use separate browser profiles for worker and admin so both can stay signed in.

1. **Resident** — Tap **Report**, choose **Lighting** in **Zone A**, enter “Lobby entrance” as the location and submit. Copy the ticket number from **My reports**.
2. **Worker** — Find that number in **Available to take**, accept and start work. The system offers jobs to on-duty workers by zone and profession. The first successful claim gets the job. Admins can also assign work manually.
3. **Worker** — Add a completion note and photo, then mark the job completed.
4. **Resident** — Review the photo, confirm and rate the repair, or request rework. The bell opens Inbox and the avatar opens profile settings and sign-out.
5. **Admin** — Open the same ticket to review its timeline and check the dashboard totals.

### Present with sample data

Choose **Enter Sandbox** on the admin dashboard. In the purple workspace, use **Demo setup** to create sample reports and **Reset demo** to restore the examples. Select **Exit Sandbox** to return to connected data.

Sandbox data stays in that browser. To sign in with the dashboard's sample accounts, set `$env:VITE_USE_MOCK = 'true'` before starting Vite and use `admin@gmail.com` with `password123`. To return to Supabase sign-in, clear `VITE_USE_MOCK` and restart Vite.

## Architecture

```mermaid
flowchart LR
    R["Resident app<br/>Flutter and Dart"] --> SVC["Supabase"]
    W["Worker dashboard<br/>React and TypeScript"] --> SVC
    A["Admin dashboard<br/>React and TypeScript"] --> SVC
    SVC --> AUTH["Auth"]
    SVC --> DB[("PostgreSQL")]
    SVC --> MEDIA["Private photo storage"]
    A -.->|Sandbox mode| S["Demo data in browser storage"]
```

- The Flutter app initializes Supabase in [main.dart](lib/main.dart). Its [API client](lib/live/api.dart) handles sign-in, reports and photo uploads.
- The React dashboard calls Supabase through its [API transport](admin/src/api/transport.ts) and uses ECharts for statistics.
- Visible clients call `change_revision` about every three seconds and reload relevant data when the revision changes. Residents can also pull down to refresh.

## Database

Apply the SQL files in [supabase/migrations](supabase/migrations/) in order through `0023`. Update the web dashboard before applying `0015` so staff uploads use the new photo paths. Deploy the updated `push-dispatch` after applying `0018`, and apply `0023` before distributing the updated resident app. Deploy `admin-accounts` for account management. See the [Supabase setup guide](supabase/README.md) for deployment and Firebase configuration. Use that project's URL and publishable key in both clients.

For Flutter, pass the values when running or building the app. Use the same flags with `flutter.bat build apk --debug` to build an APK for your project.

```powershell
flutter.bat run --dart-define=SUPABASE_URL=https://YOUR-PROJECT.supabase.co --dart-define=SUPABASE_KEY=YOUR-PUBLISHABLE-KEY
```

For the dashboard, set these values in `admin/.env.local` and restart Vite.

```dotenv
VITE_SUPABASE_URL=https://YOUR-PROJECT.supabase.co
VITE_SUPABASE_KEY=YOUR-PUBLISHABLE-KEY
VITE_USE_MOCK=false
```

Supabase Auth manages sign-in. PostgreSQL stores profiles, tickets, timelines and community data. Photos are stored in the private `tickets` bucket and served through signed URLs. The `backend/` directory contains the earlier PHP implementation.

## Verification

After installing dependencies, run these checks from the repository root.

```powershell
flutter.bat analyze
npm.cmd --prefix admin run build
```

To check that both clients use the same Supabase project, [follow a ticket](#follow-a-ticket). The earlier Flutter HTTP tests are archived under [test/obsolete_http_mocks](test/obsolete_http_mocks/).

For offline submission, sign in while online, turn on airplane mode and submit a report. Look for the pending report under **My reports**. Restore the connection and open **My reports** to sync or select **Retry**. To verify background push, use an installed Firebase-enabled build and the [Supabase setup guide](supabase/README.md#部署后台推送).

## Further reading

[Project plan](plan/README.md) · [Design guide](plan/DESIGN.md) · [Test plan](plan/08-testing.md) · [Pre-Supabase test results](plan/REVIEW.md) · [Release checklist](plan/09-release.md)
