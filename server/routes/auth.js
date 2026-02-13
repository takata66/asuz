const express = require('express');
const router = express.Router();
const { getClient } = require('../db/pool');
const { validateLogin } = require('../validators');
const authMiddleware = require('../middleware/auth');

router.post('/login', async (req, res, next) => {
  try {
    const validation = validateLogin(req.body);
    if (!validation.valid) {
      return res.status(400).json({ error: validation.error });
    }

    const { login, password } = req.body;
    const ip = req.ip || req.connection.remoteAddress;
    const userAgent = req.headers['user-agent'] || '';

    const client = await getClient();
    try {
      const result = await client.query(
        'SELECT * FROM authenticate_user($1, $2, $3, $4)',
        [login.trim(), password, ip, userAgent]
      );
      client.release();

      const auth = result.rows[0];
      if (!auth || !auth.success) {
        return res.status(401).json({
          error: auth ? auth.message : 'Authentication failed',
        });
      }

      return res.json({
        token:    auth.token,
        userId:   auth.user_id,
        roleName: auth.role_name,
        message:  'Login successful',
      });
    } catch (err) {
      client.release();
      throw err;
    }
  } catch (err) {
    next(err);
  }
});

router.post('/logout', authMiddleware, async (req, res, next) => {
  try {
    await req.dbClient.query(
      'SELECT logout_session($1)',
      [req.sessionToken]
    );
    return res.json({ message: 'Logged out successfully' });
  } catch (err) {
    next(err);
  }
});

router.get('/session', authMiddleware, async (req, res) => {
  return res.json({
    userId:   req.user.userId,
    login:    req.user.login,
    roleName: req.user.roleName,
  });
});

router.post('/change-password', authMiddleware, async (req, res, next) => {
  try {
    const { oldPassword, newPassword } = req.body || {};
    if (!oldPassword || !newPassword) {
      return res.status(400).json({ error: 'oldPassword and newPassword are required' });
    }
    if (newPassword.length < 6) {
      return res.status(400).json({ error: 'New password must be at least 6 characters' });
    }

    const result = await req.dbClient.query(
      'SELECT * FROM change_password($1, $2, $3)',
      [req.user.userId, oldPassword, newPassword]
    );

    const row = result.rows[0];
    if (!row || !row.success) {
      return res.status(400).json({ error: row ? row.message : 'Password change failed' });
    }

    return res.json({ message: 'Password changed successfully' });
  } catch (err) {
    next(err);
  }
});

module.exports = router;
