const express = require('express');
const router = express.Router();
const authMiddleware = require('../middleware/auth');
const { requireRole } = require('../middleware/rbac');
const { validateSlaRule, validateId } = require('../validators');

router.use(authMiddleware);

router.get('/sla', requireRole('enterprise_admin', 'it_head'), async (req, res, next) => {
  try {
    const client = req.dbClient;
    const activeOnly = req.query.active !== 'false';

    let queryText = `
      SELECT sr.sla_id AS id, sr.category_id, tc.name AS category_name,
             sr.priority_level AS priority,
             sr.max_response_time_hours,
             sr.max_resolution_time_hours AS resolution_time_hours,
             sr.created_by,
             sr.effective_from, sr.effective_to
      FROM sla_rules sr
      LEFT JOIN task_categories tc ON tc.category_id = sr.category_id
    `;

    if (activeOnly) {
      queryText += ` WHERE sr.effective_from <= CURRENT_DATE
                     AND (sr.effective_to IS NULL OR sr.effective_to >= CURRENT_DATE)`;
    }

    queryText += ' ORDER BY sr.category_id, sr.priority_level';

    const result = await client.query(queryText);
    return res.json({ data: result.rows });
  } catch (err) {
    next(err);
  }
});

router.post('/sla', requireRole('enterprise_admin'), async (req, res, next) => {
  try {
    const validation = validateSlaRule(req.body);
    if (!validation.valid) return res.status(400).json({ error: validation.error });

    const { categoryId, priorityLevel, maxResponseTimeHours,
            maxResolutionTimeHours, effectiveFrom, effectiveTo } = req.body;
    const client = req.dbClient;

    const result = await client.query(`
      INSERT INTO sla_rules (category_id, priority_level, max_response_time_hours,
                             max_resolution_time_hours, created_by, effective_from, effective_to)
      VALUES ($1, $2, $3, $4, $5, $6, $7)
      RETURNING sla_id
    `, [categoryId, priorityLevel, maxResponseTimeHours,
        maxResolutionTimeHours, req.user.userId, effectiveFrom, effectiveTo || null]);

    return res.status(201).json({
      slaId: result.rows[0].sla_id,
      message: 'SLA rule created',
    });
  } catch (err) {
    next(err);
  }
});

router.put('/sla/:id', requireRole('enterprise_admin'), async (req, res, next) => {
  try {
    const idValidation = validateId(req.params.id);
    if (!idValidation.valid) return res.status(400).json({ error: idValidation.error });

    const { priorityLevel, maxResponseTimeHours,
            maxResolutionTimeHours, effectiveFrom, effectiveTo } = req.body;
    const client = req.dbClient;
    const slaId = idValidation.value;

    const setClauses = [];
    const params = [];
    let idx = 1;

    if (priorityLevel !== undefined) {
      setClauses.push(`priority_level = $${idx++}`);
      params.push(priorityLevel);
    }
    if (maxResponseTimeHours !== undefined) {
      setClauses.push(`max_response_time_hours = $${idx++}`);
      params.push(maxResponseTimeHours);
    }
    if (maxResolutionTimeHours !== undefined) {
      setClauses.push(`max_resolution_time_hours = $${idx++}`);
      params.push(maxResolutionTimeHours);
    }
    if (effectiveFrom !== undefined) {
      setClauses.push(`effective_from = $${idx++}`);
      params.push(effectiveFrom);
    }
    if (effectiveTo !== undefined) {
      setClauses.push(`effective_to = $${idx++}`);
      params.push(effectiveTo);
    }

    if (setClauses.length === 0) {
      return res.status(400).json({ error: 'No fields to update' });
    }

    params.push(slaId);
    const result = await client.query(
      `UPDATE sla_rules SET ${setClauses.join(', ')} WHERE sla_id = $${idx} RETURNING sla_id`,
      params
    );

    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'SLA rule not found' });
    }

    return res.json({ message: 'SLA rule updated' });
  } catch (err) {
    next(err);
  }
});

router.delete('/sla/:id', requireRole('enterprise_admin'), async (req, res, next) => {
  try {
    const idValidation = validateId(req.params.id);
    if (!idValidation.valid) return res.status(400).json({ error: idValidation.error });

    const client = req.dbClient;
    const result = await client.query(
      'UPDATE sla_rules SET effective_to = CURRENT_DATE WHERE sla_id = $1 RETURNING sla_id',
      [idValidation.value]
    );

    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'SLA rule not found' });
    }

    return res.json({ message: 'SLA rule deactivated' });
  } catch (err) {
    next(err);
  }
});

router.get('/categories', async (req, res, next) => {
  try {
    const result = await req.dbClient.query(
      `SELECT category_id AS id, name, description, parent_category_id FROM task_categories ORDER BY name`
    );
    return res.json({ data: result.rows });
  } catch (err) {
    next(err);
  }
});

router.get('/locations', async (req, res, next) => {
  try {
    const result = await req.dbClient.query(`
      SELECT l.location_id AS id, l.department_id, d.name AS department_name,
             l.building, l.floor, l.room, l.workplace_description
      FROM locations l
      LEFT JOIN departments d ON d.department_id = l.department_id
      ORDER BY l.building, l.floor, l.room
    `);
    return res.json({ data: result.rows });
  } catch (err) {
    next(err);
  }
});

router.get('/statuses', async (req, res, next) => {
  try {
    const result = await req.dbClient.query(
      'SELECT status_id, status_name, description FROM statuses ORDER BY status_id'
    );
    return res.json({ data: result.rows });
  } catch (err) {
    next(err);
  }
});

router.get('/materials', async (req, res, next) => {
  try {
    const result = await req.dbClient.query(
      `SELECT material_id AS id, material_name AS name, description, material_quantity AS stock_quantity FROM materials ORDER BY material_name`
    );
    return res.json({ data: result.rows });
  } catch (err) {
    next(err);
  }
});

router.post('/materials', authMiddleware, requireRole('it_head'), async (req, res, next) => {
  try {
    const { name, description, quantity } = req.body;
    if (!name || typeof name !== 'string' || name.trim().length < 1) {
      return res.status(400).json({ error: 'Material name is required' });
    }
    const result = await req.dbClient.query(
      'INSERT INTO materials (material_name, description, material_quantity) VALUES ($1, $2, $3) RETURNING material_id',
      [name.trim(), description || null, parseInt(quantity) || 0]
    );
    return res.status(201).json({ id: result.rows[0].material_id, message: 'Material created' });
  } catch (err) {
    next(err);
  }
});

router.put('/materials/:id', authMiddleware, requireRole('it_head'), async (req, res, next) => {
  try {
    const idVal = validateId(req.params.id);
    if (!idVal.valid) return res.status(400).json({ error: idVal.error });

    const { name, description, quantity } = req.body;
    const setClauses = [];
    const params = [];
    let idx = 1;

    if (name !== undefined) { setClauses.push(`material_name = $${idx++}`); params.push(name.trim()); }
    if (description !== undefined) { setClauses.push(`description = $${idx++}`); params.push(description); }
    if (quantity !== undefined) { setClauses.push(`material_quantity = $${idx++}`); params.push(parseInt(quantity)); }

    if (setClauses.length === 0) return res.status(400).json({ error: 'No fields to update' });

    params.push(idVal.value);
    const result = await req.dbClient.query(
      `UPDATE materials SET ${setClauses.join(', ')} WHERE material_id = $${idx} RETURNING material_id`,
      params
    );
    if (result.rows.length === 0) return res.status(404).json({ error: 'Material not found' });

    return res.json({ message: 'Material updated' });
  } catch (err) {
    next(err);
  }
});

router.delete('/materials/:id', authMiddleware, requireRole('it_head'), async (req, res, next) => {
  try {
    const idVal = validateId(req.params.id);
    if (!idVal.valid) return res.status(400).json({ error: idVal.error });

    const result = await req.dbClient.query(
      'DELETE FROM materials WHERE material_id = $1 RETURNING material_id',
      [idVal.value]
    );
    if (result.rows.length === 0) return res.status(404).json({ error: 'Material not found' });

    return res.json({ message: 'Material deleted' });
  } catch (err) {
    next(err);
  }
});

router.post('/departments', authMiddleware, requireRole('enterprise_admin', 'it_head'), async (req, res, next) => {
  try {
    const { name, description, parentDepartmentId, contactPhone } = req.body;
    if (!name || typeof name !== 'string' || name.trim().length < 1) {
      return res.status(400).json({ error: 'Department name is required' });
    }
    const result = await req.dbClient.query(
      `INSERT INTO departments (name, description, parent_department_id, contact_phone)
       VALUES ($1, $2, $3, $4) RETURNING department_id`,
      [name.trim(), description || null, parentDepartmentId || null, contactPhone || null]
    );
    return res.status(201).json({ id: result.rows[0].department_id, message: 'Department created' });
  } catch (err) {
    next(err);
  }
});

router.put('/departments/:id', authMiddleware, requireRole('enterprise_admin', 'it_head'), async (req, res, next) => {
  try {
    const idVal = validateId(req.params.id);
    if (!idVal.valid) return res.status(400).json({ error: idVal.error });

    const { name, description, parentDepartmentId, contactPhone } = req.body;
    const setClauses = [];
    const params = [];
    let idx = 1;

    if (name !== undefined) { setClauses.push(`name = $${idx++}`); params.push(name.trim()); }
    if (description !== undefined) { setClauses.push(`description = $${idx++}`); params.push(description); }
    if (parentDepartmentId !== undefined) { setClauses.push(`parent_department_id = $${idx++}`); params.push(parentDepartmentId || null); }
    if (contactPhone !== undefined) { setClauses.push(`contact_phone = $${idx++}`); params.push(contactPhone); }

    if (setClauses.length === 0) return res.status(400).json({ error: 'No fields to update' });

    params.push(idVal.value);
    const result = await req.dbClient.query(
      `UPDATE departments SET ${setClauses.join(', ')} WHERE department_id = $${idx} RETURNING department_id`,
      params
    );
    if (result.rows.length === 0) return res.status(404).json({ error: 'Department not found' });

    return res.json({ message: 'Department updated' });
  } catch (err) {
    next(err);
  }
});

router.delete('/departments/:id', authMiddleware, requireRole('enterprise_admin', 'it_head'), async (req, res, next) => {
  try {
    const idVal = validateId(req.params.id);
    if (!idVal.valid) return res.status(400).json({ error: idVal.error });

    const result = await req.dbClient.query(
      'DELETE FROM departments WHERE department_id = $1 RETURNING department_id',
      [idVal.value]
    );
    if (result.rows.length === 0) return res.status(404).json({ error: 'Department not found' });

    return res.json({ message: 'Department deleted' });
  } catch (err) {
    next(err);
  }
});

router.get('/departments', async (req, res, next) => {
  try {
    const result = await req.dbClient.query(`
      SELECT d.department_id AS id, d.name, d.description,
             d.parent_department_id, d.contact_phone,
             p.name AS parent_name
      FROM departments d
      LEFT JOIN departments p ON p.department_id = d.parent_department_id
      ORDER BY d.name
    `);
    return res.json({ data: result.rows });
  } catch (err) {
    next(err);
  }
});

router.get('/employees', authMiddleware, requireRole('it_head'), async (req, res, next) => {
  try {
    const result = await req.dbClient.query(`
      SELECT e.employee_id, e.user_id, e.position,
             d.name AS department_name, d.department_id,
             pgp_sym_decrypt(u.first_name, current_setting('app.encryption_key')) AS first_name,
             pgp_sym_decrypt(u.last_name,  current_setting('app.encryption_key')) AS last_name,
             u.login
      FROM employees e
      JOIN users u ON u.user_id = e.user_id
      LEFT JOIN departments d ON d.department_id = e.department_id
      ORDER BY e.employee_id
    `);
    return res.json({ data: result.rows });
  } catch (err) {
    next(err);
  }
});

router.put('/employees/:id', authMiddleware, requireRole('it_head'), async (req, res, next) => {
  try {
    const idVal = validateId(req.params.id);
    if (!idVal.valid) return res.status(400).json({ error: idVal.error });

    const { position, departmentId } = req.body;
    const setClauses = [];
    const params = [];
    let idx = 1;

    if (position !== undefined) { setClauses.push(`position = $${idx++}`); params.push(position); }
    if (departmentId !== undefined) { setClauses.push(`department_id = $${idx++}`); params.push(departmentId); }

    if (setClauses.length === 0) return res.status(400).json({ error: 'No fields to update' });

    params.push(idVal.value);
    const result = await req.dbClient.query(
      `UPDATE employees SET ${setClauses.join(', ')} WHERE employee_id = $${idx} RETURNING employee_id`,
      params
    );
    if (result.rows.length === 0) return res.status(404).json({ error: 'Employee not found' });

    return res.json({ message: 'Employee updated' });
  } catch (err) {
    next(err);
  }
});

router.get('/employees/:id/skills', authMiddleware, requireRole('it_head'), async (req, res, next) => {
  try {
    const idVal = validateId(req.params.id);
    if (!idVal.valid) return res.status(400).json({ error: idVal.error });

    const result = await req.dbClient.query(`
      SELECT es.skill_id, s.name AS skill_name, s.description,
             es.proficiency_level
      FROM employee_skills es
      JOIN skills s ON s.skill_id = es.skill_id
      WHERE es.employee_id = $1
      ORDER BY s.name
    `, [idVal.value]);

    return res.json({ data: result.rows });
  } catch (err) {
    next(err);
  }
});

router.post('/employees/:id/skills', authMiddleware, requireRole('it_head'), async (req, res, next) => {
  try {
    const idVal = validateId(req.params.id);
    if (!idVal.valid) return res.status(400).json({ error: idVal.error });

    const { skillId, proficiencyLevel } = req.body;
    if (!skillId) return res.status(400).json({ error: 'skillId is required' });
    const level = parseInt(proficiencyLevel) || 3;
    if (level < 1 || level > 5) return res.status(400).json({ error: 'proficiencyLevel must be 1-5' });

    await req.dbClient.query(
      `INSERT INTO employee_skills (employee_id, skill_id, proficiency_level)
       VALUES ($1, $2, $3)
       ON CONFLICT (employee_id, skill_id) DO UPDATE SET proficiency_level = $3`,
      [idVal.value, skillId, level]
    );

    return res.status(201).json({ message: 'Skill added' });
  } catch (err) {
    next(err);
  }
});

router.delete('/employees/:id/skills/:skillId', authMiddleware, requireRole('it_head'), async (req, res, next) => {
  try {
    const idVal = validateId(req.params.id);
    if (!idVal.valid) return res.status(400).json({ error: idVal.error });
    const skillVal = validateId(req.params.skillId);
    if (!skillVal.valid) return res.status(400).json({ error: skillVal.error });

    const result = await req.dbClient.query(
      'DELETE FROM employee_skills WHERE employee_id = $1 AND skill_id = $2 RETURNING employee_id',
      [idVal.value, skillVal.value]
    );
    if (result.rows.length === 0) return res.status(404).json({ error: 'Skill not found for employee' });

    return res.json({ message: 'Skill removed' });
  } catch (err) {
    next(err);
  }
});

router.get('/skills', async (req, res, next) => {
  try {
    const result = await req.dbClient.query('SELECT skill_id AS id, name, description FROM skills ORDER BY name');
    return res.json({ data: result.rows });
  } catch (err) {
    next(err);
  }
});

module.exports = router;
