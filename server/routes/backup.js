const express = require('express');
const router = express.Router();
const authMiddleware = require('../middleware/auth');
const { requireRole } = require('../middleware/rbac');
const {
  performFullBackup,
  performIncrementalBackup,
  performRestore,
  listBackups,
  getBackupStatus,
} = require('../services/backup');

router.use(authMiddleware);
router.use(requireRole('it_head', 'enterprise_admin'));

router.post('/full', async (req, res, next) => {
  try {
    const client = req.dbClient;
    const result = await performFullBackup(client, req.user.userId);

    return res.status(201).json({
      message: 'Full backup completed successfully',
      backup: result,
    });
  } catch (err) {
    console.error('[Backup] Full backup error:', err.message);
    return res.status(500).json({
      error: 'Full backup failed',
      details: err.message,
    });
  }
});

router.post('/incremental', async (req, res, next) => {
  try {
    const client = req.dbClient;
    const result = await performIncrementalBackup(client, req.user.userId);

    return res.status(201).json({
      message: 'Incremental backup completed successfully',
      backup: result,
    });
  } catch (err) {
    console.error('[Backup] Incremental backup error:', err.message);
    return res.status(500).json({
      error: 'Incremental backup failed',
      details: err.message,
    });
  }
});

router.post('/restore', requireRole('it_head'), async (req, res, next) => {
  try {
    const { backupFile } = req.body;
    if (!backupFile || typeof backupFile !== 'string') {
      return res.status(400).json({ error: 'backupFile is required' });
    }

    const client = req.dbClient;
    const result = await performRestore(client, req.user.userId, backupFile);

    return res.json({
      message: 'Restore completed successfully',
      restore: result,
    });
  } catch (err) {
    console.error('[Backup] Restore error:', err.message);
    return res.status(500).json({
      error: 'Restore failed',
      details: err.message,
    });
  }
});

router.get('/list', async (req, res, next) => {
  try {
    const client = req.dbClient;
    const data = await listBackups(client);
    return res.json({ data: data.logs || [], files: data.files || [] });
  } catch (err) {
    next(err);
  }
});

router.get('/status', async (req, res, next) => {
  try {
    const client = req.dbClient;
    const status = await getBackupStatus(client);

    return res.json(status);
  } catch (err) {
    next(err);
  }
});

module.exports = router;
