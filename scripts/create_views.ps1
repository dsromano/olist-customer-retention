# create_views.ps1
# Builds schema "analytics" (the analysis views) in database "olist" and runs
# the validation checks. Run it after load_olist.ps1, and again after every
# reload (reloading "raw" drops these views).
#
# How to run:
#   powershell -ExecutionPolicy Bypass -File scripts\create_views.ps1
#
# The password is asked with hidden input and removed at the end.

param(
    [string]$HostName = "localhost",
    [int]$Port = 5432,
    [string]$User = "postgres",
    [string]$Database = "olist"
)

$ErrorActionPreference = "Stop"
$psql = "C:\Program Files\PostgreSQL\18\bin\psql.exe"
$repoRoot = Split-Path -Parent $PSScriptRoot

function Invoke-Psql {
    param([string[]]$PsqlArgs)
    & $psql -h $HostName -p $Port -U $User -d $Database -v ON_ERROR_STOP=1 -X @PsqlArgs
    if ($LASTEXITCODE -ne 0) { throw "psql failed (exit code $LASTEXITCODE)" }
}

$setPassword = $false
try {
    if (-not $env:PGPASSWORD) {
        $secure = Read-Host -AsSecureString "PostgreSQL password for user '$User'"
        $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
        try { $env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
        finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
        $setPassword = $true
    }

    Push-Location $repoRoot
    try {
        Write-Host "Creating the analytics views..."
        Invoke-Psql -PsqlArgs @("-q", "-c", "SET client_min_messages = warning", "-f", "sql/10_analytics_views.sql")
        Write-Host "Running the validation checks..."
        Invoke-Psql -PsqlArgs @("-f", "sql/11_validate_views.sql")
    } finally { Pop-Location }

    Write-Host ""
    Write-Host "Done. Every check above must say OK." -ForegroundColor Green
}
finally {
    if ($setPassword) { Remove-Item Env:\PGPASSWORD -ErrorAction SilentlyContinue }
}
