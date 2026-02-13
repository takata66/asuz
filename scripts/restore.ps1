# ============================================================
# ASUZ - Restore Script (pg_restore --clean, no DROP DATABASE)
# ============================================================
# Restores from a pg_dump custom-format (.dump) file.
# Uses --clean --if-exists to drop/recreate objects IN-PLACE
# without dropping the database itself, so active connections
# (e.g. Node.js server) are not terminated.
# Exit codes: 0 = success, 1 = error
# ============================================================
param(
    [Parameter(Mandatory=$true)]
    [string]$BackupFile,
    [string]$PgBinPath  = "C:\Program Files\PostgreSQL\18\bin",
    [string]$DbHost     = "localhost",
    [string]$DbPort     = "5432",
    [string]$DbName     = "asuz_db",
    [string]$DbUser     = "postgres",
    [string]$DbPassword = ""
)

$ErrorActionPreference = "Stop"

try {
    if (-not (Test-Path $BackupFile)) {
        throw "Backup file not found: $BackupFile"
    }

    $env:PGPASSWORD = $DbPassword
    $pgRestore = Join-Path $PgBinPath "pg_restore.exe"
    $psql      = Join-Path $PgBinPath "psql.exe"

    if (-not (Test-Path $pgRestore)) {
        throw "pg_restore not found at: $pgRestore"
    }

    $startTime = Get-Date

    # Restore using --clean --if-exists: drops and recreates all objects
    # without dropping the database itself. Safe for live connections.
    & $pgRestore -h $DbHost -p $DbPort -U $DbUser -d $DbName --clean --if-exists --no-owner --role=postgres $BackupFile 2>&1 | Out-Null

    # Re-apply post-restore migrations
    $scriptsRoot = Split-Path -Parent $PSScriptRoot
    $dbDir       = Join-Path $scriptsRoot "database"
    $serverDbDir = Join-Path $scriptsRoot "server" "db"

    # 1. Ensure master_key_store table and MEK exist
    & $psql -h $DbHost -p $DbPort -U $DbUser -d $DbName -c "CREATE TABLE IF NOT EXISTS master_key_store (key_id SERIAL PRIMARY KEY, key_value TEXT NOT NULL, created_at TIMESTAMPTZ DEFAULT NOW()); ALTER TABLE master_key_store ENABLE ROW LEVEL SECURITY; ALTER TABLE master_key_store FORCE ROW LEVEL SECURITY; INSERT INTO master_key_store (key_value) SELECT 'ASUZ_MEK_2026_NewMaster_v2!' WHERE NOT EXISTS (SELECT 1 FROM master_key_store);" 2>&1 | Out-Null

    # 2. Apply MEK functions migration
    $mekMigration = Join-Path $dbDir "15_mek_to_db.sql"
    if (Test-Path $mekMigration) {
        & $psql -h $DbHost -p $DbPort -U $DbUser -d $DbName -f $mekMigration 2>&1 | Out-Null
    }

    # 3. Apply auto_assign_task function
    $autoAssignFn = Join-Path $serverDbDir "auto_assign_fn.sql"
    if (Test-Path $autoAssignFn) {
        & $psql -h $DbHost -p $DbPort -U $DbUser -d $DbName -f $autoAssignFn 2>&1 | Out-Null
    }

    # 4. Re-grant logout_session to business roles
    & $psql -h $DbHost -p $DbPort -U $DbUser -d $DbName -c "GRANT EXECUTE ON FUNCTION logout_session(VARCHAR) TO role_customer, role_it_specialist, role_it_head, role_enterprise_admin;" 2>&1 | Out-Null

    # 5. Ensure materials.description column exists
    & $psql -h $DbHost -p $DbPort -U $DbUser -d $DbName -c "ALTER TABLE materials ADD COLUMN IF NOT EXISTS description TEXT;" 2>&1 | Out-Null

    # Verify restore - check if DB is usable
    $testResult = & $psql -h $DbHost -p $DbPort -U $DbUser -d $DbName -t -A -c "SELECT COUNT(*) FROM users;" 2>$null
    $testResult = ($testResult | Out-String).Trim()
    if (-not $testResult -or $testResult -eq "0") {
        throw "Restore verification failed - users table empty or missing"
    }

    $endTime = Get-Date
    $duration = [math]::Round(($endTime - $startTime).TotalMilliseconds)

    $result = @{
        success    = $true
        dbName     = $DbName
        backupFile = $BackupFile
        message    = "Database restored successfully"
        durationMs = $duration
        usersCount = [int]$testResult
    }
    $json = $result | ConvertTo-Json -Compress
    Write-Output $json
    exit 0
}
catch {
    $errorResult = @{
        success = $false
        error   = $_.Exception.Message
    }
    $json = $errorResult | ConvertTo-Json -Compress
    Write-Output $json
    exit 1
}
finally {
    $env:PGPASSWORD = ""
}
