const express = require('express');
const router = express.Router();
const authMiddleware = require('../middleware/auth');
const { validateId } = require('../validators');

router.use(authMiddleware);

router.get('/', async (req, res, next) => {
  try {
    const client = req.dbClient;
    const limit = Math.min(parseInt(req.query.limit) || 50, 100);
    const offset = parseInt(req.query.offset) || 0;

    const result = await client.query(`
      SELECT n.notification_id AS id, n.task_id, n.notification_type AS type,
             n.message, n.sent_at, n.is_read
      FROM notifications n
      WHERE n.user_id = $1
      ORDER BY n.sent_at DESC
      LIMIT $2 OFFSET $3
    `, [req.user.userId, limit, offset]);

    return res.json({ data: result.rows });
  } catch (err) {
    next(err);
  }
});

router.get('/unread', async (req, res, next) => {
  try {
    const client = req.dbClient;
    const result = await client.query(
      'SELECT COUNT(*) AS count FROM notifications WHERE user_id = $1 AND is_read = false',
      [req.user.userId]
    );

    return res.json({ count: parseInt(result.rows[0].count) });
  } catch (err) {
    next(err);
  }
});

router.put('/read-all', async (req, res, next) => {
  try {
    const client = req.dbClient;
    await client.query(
      'UPDATE notifications SET is_read = true WHERE user_id = $1 AND is_read = false',
      [req.user.userId]
    );

    return res.json({ message: 'All notifications marked as read' });
  } catch (err) {
    next(err);
  }
});

router.put('/:id/read', async (req, res, next) => {
  try {
    const idValidation = validateId(req.params.id);
    if (!idValidation.valid) return res.status(400).json({ error: idValidation.error });

    const client = req.dbClient;
    const result = await client.query(
      'UPDATE notifications SET is_read = true WHERE notification_id = $1 AND user_id = $2 RETURNING notification_id',
      [idValidation.value, req.user.userId]
    );

    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Notification not found' });
    }

    return res.json({ message: 'Notification marked as read' });
  } catch (err) {
    next(err);
  }
});

module.exports = router;
