# Launch from the repository root. Requires a separate, running local MariaDB.
param([string]$Database='myhanns_local',[int]$Port=3306,[string]$User='root',[string]$Xampp='C:\xampp')
$ErrorActionPreference='Stop'
if($Database -notmatch '^myhanns_[A-Za-z0-9_]+$'){throw 'Choose a dedicated myhanns_ database.'}
$php=Join-Path $Xampp 'php/php.exe'
$mysql=Join-Path $Xampp 'mysql/bin/mysql.exe'
$env:APP_ENV='local'
$env:DB_DSN="mysql:host=127.0.0.1;port=$Port;dbname=$Database;charset=utf8mb4"
$env:DB_USER=$User
Push-Location (Join-Path $PSScriptRoot '../..')
try {
    $previous=$env:MYSQL_PWD
    try {
        $env:MYSQL_PWD=$env:DB_PASSWORD
        & $mysql -h 127.0.0.1 -P $Port -u $User -e "CREATE DATABASE IF NOT EXISTS $Database CHARACTER SET utf8mb4"
        if($LASTEXITCODE){ throw 'Check the XAMPP MySQL service, port and credentials.' }
    } finally { $env:MYSQL_PWD=$previous }
    & $php backend/bin/console.php migrate
    if($LASTEXITCODE){throw 'Migration failed.'}
    if($env:INITIAL_PASSWORD){
        & $php backend/bin/local.php
        if($LASTEXITCODE){throw 'Account setup failed.'}
        Remove-Item Env:INITIAL_PASSWORD
    }
    & $php -d extension=gd -d upload_max_filesize=5M -d post_max_size=20M -S 127.0.0.1:8129 -t backend/public backend/public/index.php
} finally { Pop-Location }
