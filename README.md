# MyHanns

MyHanns connects the Flutter resident app, the React admin and worker dashboards and a PHP 8.2 service backed by MariaDB. See the [end-to-end review](plan/REVIEW.md) for the verified workflows and remaining release work.

## Run locally on Windows

From the repository root, start MySQL in XAMPP. Use a disposable database and synthetic data. The helper assumes XAMPP at C:\xampp, MariaDB on port 3306 and a local root user. Override these with -Xampp, -Port and -User. Set DB_PASSWORD in the process environment if required. Use PowerShell 7.

In the first terminal, use the local demo password password123 or choose a temporary password of 10 to 72 bytes. This creates missing example accounts only. On later runs omit INITIAL_PASSWORD.

```powershell
$env:INITIAL_PASSWORD = Read-Host 'Local demo password' -MaskInput
./backend/bin/local.ps1
```

The script creates myhanns_local, migrates it and serves the API on 127.0.0.1 port 8129. [Check API health](http://127.0.0.1:8129/api/v1/health). Use an empty database for the first install. The legacy backend_workflow_migration.sql is a separate prototype and cannot be applied to this schema.

In another terminal, start the web dashboard.

```powershell
Set-Location admin
npm.cmd ci
npm.cmd run dev -- --host 127.0.0.1
```

Open the URL printed by Vite. The default proxy forwards /api/v1 to PHP. Use admin@gmail.com or staff@gmail.com. Admin can enter the purple sandbox to rehearse using separate local data. Use VITE_USE_MOCK=true only for a fully offline dashboard session.

With a running Android emulator and Flutter on PATH, start the resident app from the root.

```powershell
flutter.bat pub get
flutter.bat run
```

Sign in as resident@gmail.com. The debug app uses http://10.0.2.2:8129 to reach the host. For another host pass --dart-define=API_ORIGIN=https://your-host without a trailing slash. Release builds require HTTPS. The APK contains no database or backend. Self-registration is enabled in the local profile. For real users decide how to verify residency before enabling ALLOW_REGISTRATION.

## Try one report

1. Submit a lighting report for Zone A. Record its number.
2. In the worker dashboard choose Available to take, open that number, accept and start it. Attach a JPEG, PNG or WebP completion photo and mark it completed.
3. Keep the resident detail screen open. The app and dashboard check for updates every three seconds while visible. Pull down to retry manually. Confirm the repair or request rework. A confirmed repair accepts one rating.
4. Inspect the same number and timeline as admin. Check the totals. Enter sandbox, create a fictional resident and exit. The live report stays separate.

## Service operations

Set DB_DSN, DB_USER and DB_PASSWORD in the process that runs each CLI command. Use a dedicated account with only the necessary privileges in a hosted environment. Store settings outside the public directory. The local script sets its environment only in its own terminal.

```powershell
$env:DB_DSN = 'mysql:host=127.0.0.1;port=3306;dbname=myhanns_local;charset=utf8mb4'
$env:DB_USER = 'root'
C:/xampp/php/php.exe backend/bin/console.php migrate
C:/xampp/php/php.exe backend/bin/console.php jobs
```

Schedule jobs every minute for expired sessions, throttling cleanup and 48-hour confirmations. The development server does not install a scheduled task. For a first admin use console.php admin EMAIL NAME with INITIAL_PASSWORD set. For an operator-assisted reset, verify identity, set INITIAL_PASSWORD, then run console.php reset-password EMAIL. This revokes existing sessions. Clear the variable afterward.

Keep only backend/public under the web document root and route /api/v1/* to index.php. Proxy web and API on the same origin. Enable PDO MySQL, GD and mbstring. Allow at least 20 MB per request and 5 MB per file. Private images are stored as database BLOBs. Back up the whole database with mysqldump --single-transaction --hex-blob and restore into a separate empty database before switching over.

## Verification

Run tests only on a disposable instance. Create manager@example.test with the admin command using the same INITIAL_PASSWORD as the test shell. Set APP_ENV=local. Start the same API against the same database in two separate terminals on ports 18129 and 18130 for the competing claim test. The tests create accounts, posts and reports.

```powershell
# Terminal 1
C:/xampp/php/php.exe -d extension=gd -S 127.0.0.1:18129 -t backend/public backend/public/index.php
# Terminal 2
C:/xampp/php/php.exe -d extension=gd -S 127.0.0.1:18130 -t backend/public backend/public/index.php
```

In the test shell with the same environment, run the following from the root.

```powershell
node backend/tests/workflow.mjs
node backend/tests/claim.mjs
flutter.bat test --no-pub --dart-define=API_ORIGIN=http://127.0.0.1:18129
flutter.bat build apk --debug --no-pub
npm.cmd --prefix admin run build
```

The live Flutter test skips unless the loopback test origin is supplied. Use [the implementation plan](plan/README.md) for the remaining milestones.
