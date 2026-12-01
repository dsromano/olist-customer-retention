# load_olist.ps1
# Creates the PostgreSQL database "olist" (if it does not exist) and loads the
# 9 Olist CSV files into schema "raw". Safe to run again: it rebuilds "raw".
#
# How to run (from any folder):
#   powershell -ExecutionPolicy Bypass -File scripts\load_olist.ps1
#
# The script asks for the PostgreSQL password with hidden input. The password
# is kept only in this process's memory and is removed at the end. It is never
# written to disk, printed, or passed as a command-line argument.

param(
    [string]$HostName = "localhost",
    [int]$Port = 5432,
    [string]$User = "postgres",
    [string]$Database = "olist"
)

$ErrorActionPreference = "Stop"
$psql = "C:\Program Files\PostgreSQL\18\bin\psql.exe"
$repoRoot = Split-Path -Parent $PSScriptRoot

if (-not (Test-Path $psql)) { throw "psql not found at $psql" }
if (-not (Test-Path (Join-Path $repoRoot "data\raw\olist_orders_dataset.csv"))) {
    throw "CSV files not found in $repoRoot\data\raw"
}

function Invoke-Psql {
    param([string]$Db, [string[]]$PsqlArgs)
    & $psql -h $HostName -p $Port -U $User -d $Db -v ON_ERROR_STOP=1 -X @PsqlArgs
    if ($LASTEXITCODE -ne 0) { throw "psql failed (exit code $LASTEXITCODE)" }
}

$setPassword = $false
try {
    # 1. Hidden password input (skipped if PGPASSWORD is already set, e.g. in tests).
    if (-not $env:PGPASSWORD) {
        $secure = Read-Host -AsSecureString "PostgreSQL password for user '$User'"
        $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
        try { $env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
        finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
        $setPassword = $true
    }

    # 2. Check the password before doing anything else.
    Write-Host "Checking the connection..."
    Invoke-Psql -Db "postgres" -PsqlArgs @("-tAc", "SELECT 1") | Out-Null
    Write-Host "Connection OK."

    # 3. Create the database if it is missing.
    $exists = & $psql -h $HostName -p $Port -U $User -d postgres -X -tAc "SELECT 1 FROM pg_database WHERE datname = '$Database'"
    if ($exists -ne "1") {
        Write-Host "Creating database '$Database'..."
        Invoke-Psql -Db "postgres" -PsqlArgs @("-c", "CREATE DATABASE $Database ENCODING 'UTF8' TEMPLATE template0")
    } else {
        Write-Host "Database '$Database' already exists."
    }

    # 4. Build the tables, load the files, check the row counts.
    Push-Location $repoRoot
    try {
        Write-Host "Creating tables in schema 'raw'..."
        Invoke-Psql -Db $Database -PsqlArgs @("-q", "-f", "sql/01_create_raw_tables.sql")
        Write-Host "Loading CSV files (about 1-2 minutes)..."
        Invoke-Psql -Db $Database -PsqlArgs @("-f", "sql/02_load_raw.sql")
        Write-Host "Checking row counts..."
        Invoke-Psql -Db $Database -PsqlArgs @("-f", "sql/03_check_load.sql")
    } finally { Pop-Location }

    Write-Host ""
    Write-Host "Done. Every table above must say OK." -ForegroundColor Green
    Write-Host "Next: run scripts\create_views.ps1 to (re)build the analytics views."
}
finally {
    if ($setPassword) { Remove-Item Env:\PGPASSWORD -ErrorAction SilentlyContinue }
}
