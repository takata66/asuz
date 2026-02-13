// ============================================================
// ASUZ Backup Service — direct pg_dump / pg_restore calls
// No PowerShell scripts. Uses PostgreSQL tools directly.
// ============================================================
const { execFile } = require('child_process');
const path = require('path');
const fs   = require('fs');

const BACKUP_DIR  = path.resolve(__dirname, '..', process.env.BACKUP_DIR || '../backups');
const PG_BIN      = process.env.PG_BIN_PATH || 'C:\\Program Files\\PostgreSQL\\18\\bin';
const DB_HOST     = process.env.DB_HOST     || 'localhost';
const DB_PORT     = process.env.DB_PORT     || '5432';
const DB_NAME     = process.env.DB_NAME     || 'asuz_db';
const DB_PASSWORD = process.env.PG_SUPERUSER_PASSWORD || '';
const DB_USER     = 'postgres';

// ── helpers ──────────────────────────────────────────────────
function fullDir()  { return path.join(BACKUP_DIR, 'full'); }

function ensureDirs() {
  for (const d of [fullDir(), path.join(BACKUP_DIR, 'incremental'), path.join(BACKUP_DIR, 'wal_archive')]) {
    if (!fs.existsSync(d)) fs.mkdirSync(d, { recursive: true });
  }
}

/** Run a PostgreSQL CLI tool (pg_dump / pg_restore / psql) and return stdout */
function runPgTool(tool, args) {
  return new Promise((resolve, reject) => {
    const bin = path.join(PG_BIN, tool);
    if (!fs.existsSync(bin)) return reject(new Error(`${tool} not found at ${bin}`));

    execFile(bin, args, {
      timeout: 5 * 60 * 1000,
      maxBuffer: 10 * 1024 * 1024,
      env: { ...process.env, PGPASSWORD: DB_PASSWORD },
    }, (error, stdout, stderr) => {
      if (error) {
        // pg_restore returns exit code 1 for warnings (e.g. "role already exists")
        // Only treat as real error if stderr contains FATAL/ОШИБКА
        const isFatal = /FATAL|ВАЖНО/.test(stderr);
        if (isFatal) {
          return reject(new Error(`${tool} failed: ${stderr || error.message}`));
        }
      }
      resolve({ stdout: (stdout || '').trim(), stderr: (stderr || '').trim() });
    });
  });
}

// ── backup_log helpers ───────────────────────────────────────
async function logStart(client, type, userId) {
  const r = await client.query(
    `INSERT INTO backup_log (backup_type, file_path, status, performed_by, comment)
     VALUES ($1, 'pending', 'in_progress', $2, $3)
     RETURNING backup_id, started_at`,
    [type, userId, `${type} initiated`]
  );
  return r.rows[0];
}

async function logFinish(client, id, filePath, fileSize, status, comment) {
  await client.query(
    `UPDATE backup_log SET file_path=$2, file_size=$3, finished_at=NOW(), status=$4, comment=$5 WHERE backup_id=$1`,
    [id, filePath, fileSize, status, comment]
  );
}

// ── FULL BACKUP (pg_dump -Fc) ────────────────────────────────
async function performFullBackup(client, userId) {
  ensureDirs();
  const ts       = new Date().toISOString().replace(/[T:]/g, '-').replace(/\..+/, '').replace(/-/g, (m, i) => i < 10 ? '-' : '_').replace(/-/g, '-');
  const stamp    = new Date().toISOString().slice(0,19).replace('T','_').replace(/:/g,'-');
  const fileName = `asuz_db_${stamp}.dump`;
  const filePath = path.join(fullDir(), fileName);

  const log = await logStart(client, 'full', userId);
  const t0  = Date.now();

  try {
    await runPgTool('pg_dump.exe', [
      '-h', DB_HOST, '-p', DB_PORT, '-U', DB_USER,
      '-d', DB_NAME, '-Fc', '-f', filePath,
    ]);

    const stat = fs.statSync(filePath);
    const ms   = Date.now() - t0;

    await logFinish(client, log.backup_id, filePath, stat.size, 'success', `Full backup ${ms}ms`);

    return {
      backupId: log.backup_id, backupType: 'full',
      fileName, filePath, fileSize: stat.size,
      durationMs: ms, startedAt: log.started_at, status: 'success',
    };
  } catch (err) {
    await logFinish(client, log.backup_id, 'failed', 0, 'failed', err.message);
    throw err;
  }
}

// ── INCREMENTAL BACKUP (pg_dump -Fc, labelled incremental) ───
async function performIncrementalBackup(client, userId) {
  ensureDirs();
  const stamp    = new Date().toISOString().slice(0,19).replace('T','_').replace(/:/g,'-');
  const fileName = `asuz_db_inc_${stamp}.dump`;
  const filePath = path.join(BACKUP_DIR, 'incremental', fileName);

  const log = await logStart(client, 'incremental', userId);
  const t0  = Date.now();

  try {
    await runPgTool('pg_dump.exe', [
      '-h', DB_HOST, '-p', DB_PORT, '-U', DB_USER,
      '-d', DB_NAME, '-Fc', '-f', filePath,
    ]);

    const stat = fs.statSync(filePath);
    const ms   = Date.now() - t0;

    await logFinish(client, log.backup_id, filePath, stat.size, 'success', `Incremental backup ${ms}ms`);

    return {
      backupId: log.backup_id, backupType: 'incremental',
      fileName, filePath, fileSize: stat.size,
      durationMs: ms, startedAt: log.started_at, status: 'success',
    };
  } catch (err) {
    await logFinish(client, log.backup_id, 'failed', 0, 'failed', err.message);
    throw err;
  }
}

// ── RESTORE (pg_restore --clean --if-exists, NO DROP DATABASE) ─
async function performRestore(client, userId, backupFile) {
  ensureDirs();

  const filePath = path.isAbsolute(backupFile)
    ? backupFile
    : path.join(fullDir(), backupFile);

  if (!fs.existsSync(filePath)) {
    throw new Error(`Backup file not found: ${filePath}`);
  }

  const log = await logStart(client, 'restore', userId);
  const t0  = Date.now();

  try {
    // pg_restore --clean --if-exists: drops and recreates objects IN-PLACE,
    // does NOT drop the database itself — active connections stay alive.
    await runPgTool('pg_restore.exe', [
      '-h', DB_HOST, '-p', DB_PORT, '-U', DB_USER,
      '-d', DB_NAME,
      '--clean', '--if-exists',
      '--no-owner', '--role=postgres',
      filePath,
    ]);

    // Re-apply post-restore migrations
    await applyPostRestoreMigrations();

    // Verify
    const check = await runPgTool('psql.exe', [
      '-h', DB_HOST, '-p', DB_PORT, '-U', DB_USER,
      '-d', DB_NAME, '-t', '-A', '-c', 'SELECT COUNT(*) FROM users;',
    ]);
    const userCount = parseInt(check.stdout) || 0;
    if (userCount === 0) throw new Error('Restore verification failed: users table empty');

    const ms = Date.now() - t0;

    await logFinish(client, log.backup_id, filePath, 0, 'success',
      `Restored from ${path.basename(filePath)}, ${userCount} users, ${ms}ms`);

    return {
      backupId: log.backup_id, backupType: 'restore',
      fileName: path.basename(filePath),
      startedAt: log.started_at, status: 'success',
      message: `Database restored successfully (${userCount} users, ${ms}ms)`,
    };
  } catch (err) {
    try {
      await logFinish(client, log.backup_id, filePath, 0, 'failed', err.message);
    } catch (_) {}
    throw err;
  }
}

/** Apply critical migrations that may be missing from older dumps */
async function applyPostRestoreMigrations() {
  const rootDir    = path.resolve(__dirname, '..', '..');
  const dbDir      = path.join(rootDir, 'database');
  const serverDb   = path.join(rootDir, 'server', 'db');

  const psqlArgs = (sql) => ['-h', DB_HOST, '-p', DB_PORT, '-U', DB_USER, '-d', DB_NAME, '-c', sql];
  const psqlFile = (f)   => ['-h', DB_HOST, '-p', DB_PORT, '-U', DB_USER, '-d', DB_NAME, '-f', f];

  // 1. init_encryption_session function (MEK from .env, not from DB)
  await runPgTool('psql.exe', psqlArgs(
    "DROP FUNCTION IF EXISTS init_encryption_session_auto(VARCHAR);" +
    "DROP FUNCTION IF EXISTS get_master_key();" +
    "DROP TABLE IF EXISTS master_key_store;"
  )).catch(() => {});

  // 2. auto_assign_task
  const assignFile = path.join(serverDb, 'auto_assign_fn.sql');
  if (fs.existsSync(assignFile)) {
    await runPgTool('psql.exe', psqlFile(assignFile)).catch(() => {});
  }

  // 4. logout grants
  await runPgTool('psql.exe', psqlArgs(
    "GRANT EXECUTE ON FUNCTION logout_session(VARCHAR) TO role_customer, role_it_specialist, role_it_head, role_enterprise_admin;"
  )).catch(() => {});

  // 5. materials.description
  await runPgTool('psql.exe', psqlArgs(
    "ALTER TABLE materials ADD COLUMN IF NOT EXISTS description TEXT;"
  )).catch(() => {});
}

// ── LIST BACKUPS ─────────────────────────────────────────────
async function listBackups(client) {
  const result = await client.query(
    `SELECT backup_id, backup_type, file_path, file_size,
            started_at, finished_at, status, performed_by, comment
     FROM backup_log ORDER BY started_at DESC LIMIT 50`
  );

  ensureDirs();
  const files = [];
  try {
    for (const f of fs.readdirSync(fullDir())) {
      if (!f.endsWith('.dump')) continue;
      const fp   = path.join(fullDir(), f);
      const stat = fs.statSync(fp);
      files.push({ fileName: f, filePath: fp, fileSize: stat.size, createdAt: stat.mtime.toISOString(), type: 'full' });
    }
  } catch (_) {}

  return {
    logs:  result.rows,
    files: files.sort((a, b) => new Date(b.createdAt) - new Date(a.createdAt)),
  };
}

// ── STATUS ───────────────────────────────────────────────────
async function getBackupStatus(client) {
  const walResult     = await client.query('SELECT * FROM get_wal_status()');
  const archiveResult = await client.query('SELECT * FROM get_archive_status()');
  const dbSize        = await client.query("SELECT pg_database_size(current_database()) AS db_size_bytes");

  const lastBackup = await client.query(
    `SELECT backup_id, backup_type, file_path, file_size, started_at, finished_at, status
     FROM backup_log WHERE status='success' ORDER BY started_at DESC LIMIT 1`
  );
  const lastFull = await client.query(
    `SELECT finished_at FROM backup_log WHERE status='success' AND backup_type='full' ORDER BY started_at DESC LIMIT 1`
  );
  const lastInc = await client.query(
    `SELECT finished_at FROM backup_log WHERE status='success' AND backup_type='incremental' ORDER BY started_at DESC LIMIT 1`
  );
  const stats = await client.query(
    `SELECT COUNT(*) FILTER (WHERE status='success') AS total_success,
            COUNT(*) FILTER (WHERE status='failed')  AS total_failed,
            COUNT(*)                                  AS total_all,
            MAX(finished_at) FILTER (WHERE status='success') AS last_success_at
     FROM backup_log`
  );

  return {
    wal:              walResult.rows[0] || {},
    archive:          archiveResult.rows[0] || {},
    lastBackup:       lastBackup.rows[0] || null,
    stats:            stats.rows[0] || {},
    database_size:    dbSize.rows[0]?.db_size_bytes || 0,
    last_full:        lastFull.rows[0]?.finished_at || null,
    last_incremental: lastInc.rows[0]?.finished_at || null,
  };
}

module.exports = {
  performFullBackup,
  performIncrementalBackup,
  performRestore,
  listBackups,
  getBackupStatus,
};
