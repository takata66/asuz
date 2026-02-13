const express = require('express');
const router = express.Router();
const authMiddleware = require('../middleware/auth');
const { requireRole } = require('../middleware/rbac');
const { validateId, validateCreateUser } = require('../validators');
const { getClient } = require('../db/pool');

router.use(authMiddleware);

router.get('/profile', async (req, res, next) => {
  try {
    const client = req.dbClient;
    const userId = req.user.userId;

    const result = await client.query(`
      SELECT u.user_id, u.login, u.is_active, u.created_at,
             pgp_sym_decrypt(u.first_name, current_setting('app.encryption_key')) AS first_name,
             pgp_sym_decrypt(u.last_name,  current_setting('app.encryption_key')) AS last_name,
             pgp_sym_decrypt(u.email,      current_setting('app.encryption_key')) AS email,
             pgp_sym_decrypt(u.phone,      current_setting('app.encryption_key')) AS phone,
             r.role_name
      FROM users u
      LEFT JOIN user_roles ur ON ur.user_id = u.user_id
      LEFT JOIN roles r       ON r.role_id  = ur.role_id
      WHERE u.user_id = $1
    `, [userId]);

    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'User not found' });
    }

    const row = result.rows[0];

    const empResult = await client.query(`
      SELECT e.employee_id, e.position, d.name AS department_name
      FROM employees e
      LEFT JOIN departments d ON d.department_id = e.department_id
      WHERE e.user_id = $1
    `, [userId]);

    return res.json({
      user: {
        userId:     row.user_id,
        login:      row.login,
        firstName:  row.first_name,
        lastName:   row.last_name,
        email:      row.email,
        phone:      row.phone,
        role:       row.role_name,
        isActive:   row.is_active,
        createdAt:  row.created_at,
        employee:   empResult.rows[0] || null,
      },
    });
  } catch (err) {
    next(err);
  }
});

router.put('/profile', async (req, res, next) => {
  try {
    const { email, phone } = req.body;
    const client = req.dbClient;
    const userId = req.user.userId;

    const setClauses = [];
    const params = [];
    let idx = 1;

    if (email !== undefined) {
      setClauses.push(`email = pgp_sym_encrypt($${idx}, current_setting('app.encryption_key'), 'cipher-algo=aes256, compress-algo=0')`);
      params.push(email);
      idx++;
    }
    if (phone !== undefined) {
      setClauses.push(`phone = pgp_sym_encrypt($${idx}, current_setting('app.encryption_key'), 'cipher-algo=aes256, compress-algo=0')`);
      params.push(phone);
      idx++;
    }

    if (setClauses.length === 0) {
      return res.status(400).json({ error: 'No fields to update' });
    }

    // Use service-level client for UPDATE on users (not all roles have UPDATE on users table)
    const serviceClient = await getClient();
    try {
      await serviceClient.query('SELECT init_encryption_session($1)', [process.env.ENCRYPTION_MEK]);

      params.push(userId);
      await serviceClient.query(
        `UPDATE users SET ${setClauses.join(', ')} WHERE user_id = $${idx}`,
        params
      );
      serviceClient.release();
    } catch (err) {
      serviceClient.release();
      throw err;
    }

    return res.json({ message: 'Profile updated' });
  } catch (err) {
    next(err);
  }
});

router.get('/', requireRole('it_head', 'enterprise_admin'), async (req, res, next) => {
  try {
    const client = req.dbClient;
    const result = await client.query(`
      SELECT u.user_id, u.login, u.is_active, u.created_at,
             pgp_sym_decrypt(u.first_name, current_setting('app.encryption_key')) AS first_name,
             pgp_sym_decrypt(u.last_name,  current_setting('app.encryption_key')) AS last_name,
             pgp_sym_decrypt(u.email,      current_setting('app.encryption_key')) AS email,
             r.role_name
      FROM users u
      LEFT JOIN user_roles ur ON ur.user_id = u.user_id
      LEFT JOIN roles r       ON r.role_id  = ur.role_id
      ORDER BY u.user_id
    `);

    return res.json({ data: result.rows });
  } catch (err) {
    next(err);
  }
});

// ==================== CREATE USER (it_head) ====================
router.post('/', requireRole('it_head'), async (req, res, next) => {
  try {
    const validation = validateCreateUser(req.body);
    if (!validation.valid) {
      return res.status(400).json({ error: validation.error });
    }

    const { login, password, lastName, firstName, email, phone, roleName } = req.body;

    // Use service-role client for insert_user_encrypted (requires role_app_service)
    const serviceClient = await getClient();
    try {
      // Init encryption session (MEK from .env)
      await serviceClient.query('SELECT init_encryption_session($1)', [process.env.ENCRYPTION_MEK]);

      // Create user
      const userResult = await serviceClient.query(
        'SELECT insert_user_encrypted($1, $2, $3, $4, $5, $6) AS user_id',
        [login.trim(), password, lastName.trim(), firstName.trim(), email.trim(), phone || null]
      );
      const userId = userResult.rows[0].user_id;

      // Assign role
      await serviceClient.query(
        `INSERT INTO user_roles (user_id, role_id)
         VALUES ($1, (SELECT role_id FROM roles WHERE role_name = $2))`,
        [userId, roleName]
      );

      serviceClient.release();

      return res.status(201).json({
        userId,
        message: 'User created successfully',
      });
    } catch (err) {
      serviceClient.release();
      // Handle duplicate login
      if (err.code === '23505') {
        return res.status(409).json({ error: 'User with this login already exists' });
      }
      throw err;
    }
  } catch (err) {
    next(err);
  }
});

router.get('/:id', requireRole('it_head', 'enterprise_admin'), async (req, res, next) => {
  try {
    const idValidation = validateId(req.params.id);
    if (!idValidation.valid) return res.status(400).json({ error: idValidation.error });

    const client = req.dbClient;
    const result = await client.query(`
      SELECT u.user_id, u.login, u.is_active, u.created_at,
             pgp_sym_decrypt(u.first_name, current_setting('app.encryption_key')) AS first_name,
             pgp_sym_decrypt(u.last_name,  current_setting('app.encryption_key')) AS last_name,
             pgp_sym_decrypt(u.email,      current_setting('app.encryption_key')) AS email,
             pgp_sym_decrypt(u.phone,      current_setting('app.encryption_key')) AS phone,
             r.role_name
      FROM users u
      LEFT JOIN user_roles ur ON ur.user_id = u.user_id
      LEFT JOIN roles r       ON r.role_id  = ur.role_id
      WHERE u.user_id = $1
    `, [idValidation.value]);

    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'User not found' });
    }

    return res.json({ user: result.rows[0] });
  } catch (err) {
    next(err);
  }
});

module.exports = router;
