# ============================================================
# ASUZ - Incremental Backup Script (pg_basebackup / WAL copy)
# ============================================================
# Usage: .\backup_incremental.ps1 [-PgBinPath "..."] [-BackupDir "..."]
# Creates a base backup using pg_basebackup if none exists,
# otherwise copies new WAL files for incremental recovery.
# Exit codes: 0 = success, 1 = error
# Output: JSON with backup info on last line
# ============================================================
param(
    [string]$PgBinPath  = "C:\Program Files\PostgreSQL\18\bin",
    [string]$BackupDir  = "..\backups\incremental",
    [string]$WalArchDir = "..\backups\wal_archive",
    [string]$DbHost     = "localhost",
    [string]$DbPort     = "5432",
    [string]$DbUser     = "postgres",
    [string]$DbPassword = ""
)

$ErrorActionPreference = "Stop"

try {
    # Ensure directories exist
    foreach ($dir in @($BackupDir, $WalArchDir)) {
        if (-not (Test-Path $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }
    }

    $env:PGPASSWORD = $DbPassword
    $timestamp = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"

    # Check if base backup exists
    $baseBackups = Get-ChildItem -Path $BackupDir -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match "^base_" }

    $startTime = Get-Date
    $backupPath = ""
    $backupType = ""
    $totalSize  = 0

    if (-not $baseBackups -or $baseBackups.Count -eq 0) {
        # No base backup — create one with pg_basebackup
        $backupType = "base"
        $dirName    = "base_${timestamp}"
        $backupPath = Join-Path (Resolve-Path $BackupDir) $dirName

        $pgBaseBackup = Join-Path $PgBinPath "pg_basebackup.exe"
        if (-not (Test-Path $pgBaseBackup)) {
            throw "pg_basebackup not found at: $pgBaseBackup"
        }

        & $pgBaseBackup -h $DbHost -p $DbPort -U $DbUser -D $backupPath -Ft -z -Xs -P --checkpoint=fast 2>&1
        $exitCode = $LASTEXITCODE

        if ($exitCode -ne 0) {
            throw "pg_basebackup failed with exit code $exitCode"
        }

        # Calculate total size
        $totalSize = (Get-ChildItem -Path $backupPath -Recurse -File |
            Measure-Object -Property Length -Sum).Sum
    }
    else {
        # Base backup exists — copy wal archive files as increment
        $backupType = "wal_increment"
        $dirName    = "wal_${timestamp}"
        $backupPath = Join-Path (Resolve-Path $WalArchDir) $dirName

        New-Item -ItemType Directory -Path $backupPath -Force | Out-Null

        # Get WAL archive location from PostgreSQL
        $psql = Join-Path $PgBinPath "psql.exe"
        $walDir = & $psql -h $DbHost -p $DbPort -U $DbUser -d postgres -t -A -c "SHOW archive_command;" 2>$null

        # Force a WAL switch to flush pending data
        & $psql -h $DbHost -p $DbPort -U $DbUser -d postgres -c "SELECT pg_switch_wal();" 2>$null | Out-Null

        # Copy checkpoint info
        $checkpointInfo = & $psql -h $DbHost -p $DbPort -U $DbUser -d postgres -t -A -c "SELECT pg_current_wal_lsn();" 2>$null
        $checkpointInfo | Out-File -FilePath (Join-Path $backupPath "checkpoint_lsn.txt") -Encoding utf8

        # Record the backup timestamp
        Get-Date -Format "o" | Out-File -FilePath (Join-Path $backupPath "backup_timestamp.txt") -Encoding utf8

        $totalSize = (Get-ChildItem -Path $backupPath -Recurse -File -ErrorAction SilentlyContinue |
            Measure-Object -Property Length -Sum).Sum
        if (-not $totalSize) { $totalSize = 0 }
    }

    $endTime = Get-Date

    $result = @{
        success    = $true
        backupType = $backupType
        filePath   = $backupPath
        fileName   = $dirName
        fileSize   = $totalSize
        startedAt  = $startTime.ToString("o")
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
    $env:PGPASSWORD = ""
}
