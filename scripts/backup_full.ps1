# ============================================================
# ASUZ - Full Backup Script (pg_dump, custom format)
# ============================================================
# Usage: .\backup_full.ps1 [-PgBinPath "C:\..."] [-BackupDir "..."] [-DbName "..."]
# Exit codes: 0 = success, 1 = error
# Output: JSON with backup info on last line
# ============================================================
param(
    [string]$PgBinPath = "C:\Program Files\PostgreSQL\18\bin",
    [string]$BackupDir = "..\backups\full",
    [string]$DbHost    = "localhost",
    [string]$DbPort    = "5432",
    [string]$DbName    = "asuz_db",
    [string]$DbUser    = "postgres",
    [string]$DbPassword = ""
)

$ErrorActionPreference = "Stop"

try {
    # Ensure backup directory exists
    if (-not (Test-Path $BackupDir)) {
        New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
    }

    # Generate filename with timestamp
    $timestamp = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
    $fileName  = "asuz_db_${timestamp}.dump"
    $filePath  = Join-Path (Resolve-Path $BackupDir) $fileName

    # Set password env var for pg_dump
    $env:PGPASSWORD = $DbPassword

    # Build pg_dump command
    $pgDump = Join-Path $PgBinPath "pg_dump.exe"
    if (-not (Test-Path $pgDump)) {
        throw "pg_dump not found at: $pgDump"
    }

    # Run pg_dump with custom format (-Fc) for compression
    $startTime = Get-Date
    & $pgDump -h $DbHost -p $DbPort -U $DbUser -d $DbName -Fc -f $filePath 2>&1
    $exitCode = $LASTEXITCODE

    if ($exitCode -ne 0) {
        throw "pg_dump failed with exit code $exitCode"
    }

    $endTime = Get-Date
    $fileInfo = Get-Item $filePath
    $fileSize = $fileInfo.Length

    # Output JSON result (parsed by Node.js)
    $result = @{
        success   = $true
        filePath  = $filePath
        fileName  = $fileName
        fileSize  = $fileSize
        startedAt = $startTime.ToString("o")
        finishedAt = $endTime.ToString("o")
        durationMs = [math]::Round(($endTime - $startTime).TotalMilliseconds)
    } | ConvertTo-Json -Compress

    Write-Output $result
    exit 0
}
catch {
    $errorResult = @{
        success = $false
        error   = $_.Exception.Message
    } | ConvertTo-Json -Compress

    Write-Output $errorResult
    exit 1
}
finally {
    # Clear password from environment
    $env:PGPASSWORD = ""
}
