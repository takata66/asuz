const express = require('express');
const router = express.Router();
const authMiddleware = require('../middleware/auth');
const { requireRole } = require('../middleware/rbac');
const { validateId, validateWorkLog, validateReview, validateMaterial, validateClarification } = require('../validators');
const { encryptValue } = require('../services/encryption');
const { manualAssign } = require('../services/autoAssignment');
const {
  notifyStatusChange, notifyClarificationRequested,
  notifyReviewResult, notifyTaskClosed,
  notifyTaskForReview, notifyReassigned,
} = require('../services/notifications');

router.use(authMiddleware);

async function getCurrentStatus(client, taskId) {
  const result = await client.query(`
    SELECT s.status_name, s.status_id
    FROM status_history sh
    JOIN statuses s ON s.status_id = sh.status_id
    WHERE sh.task_id = $1
    ORDER BY sh.changed_at DESC, sh.history_id DESC
    LIMIT 1
  `, [taskId]);
  return result.rows[0] || null;
}

async function setStatus(client, taskId, statusName, changedBy, comment) {
  const statusResult = await client.query(
    'SELECT status_id FROM statuses WHERE status_name = $1', [statusName]
  );
  if (statusResult.rows.length === 0) {
    throw Object.assign(new Error(`Unknown status: ${statusName}`), { statusCode: 400 });
  }
  await client.query(`
    INSERT INTO status_history (task_id, status_id, changed_by, comment)
    VALUES ($1, $2, $3, $4)
  `, [taskId, statusResult.rows[0].status_id, changedBy, comment || null]);
}

async function getEmployeeId(client, userId) {
  const result = await client.query(
    'SELECT employee_id FROM employees WHERE user_id = $1', [userId]
  );
  return result.rows.length > 0 ? result.rows[0].employee_id : null;
}

router.get('/', async (req, res, next) => {
  try {
    const client = req.dbClient;
    const page = Math.max(1, parseInt(req.query.page, 10) || 1);
    const limit = Math.min(100, Math.max(1, parseInt(req.query.limit, 10) || 20));
    const offset = (page - 1) * limit;
    const statusFilter = req.query.status || null;

    let queryText;
    let params;

    if (req.user.roleName === 'it_specialist') {
      const employeeId = await getEmployeeId(client, req.user.userId);
      if (!employeeId) {
        return res.status(400).json({ error: 'User is not linked to an employee record' });
      }

      queryText = `
        SELECT t.task_id AS id, t.priority, t.deadline, t.created_at,
               r.request_id, r.subject AS title,
               tc.name AS category_name,
               s.status_name AS status,
               l.building, l.room,
               CONCAT(l.building, ' — ', l.room) AS location_name,
               cu.login AS requester_name,
               al.assigned_at
        FROM tasks t
        JOIN requests r ON r.request_id = t.request_id
        LEFT JOIN users cu ON cu.user_id = r.customer_id
        LEFT JOIN task_categories tc ON tc.category_id = r.category_id
        LEFT JOIN locations l ON l.location_id = r.location_id
        JOIN assignment_log al ON al.task_id = t.task_id AND al.unassigned_at IS NULL
        LEFT JOIN LATERAL (
          SELECT sh.status_id
          FROM status_history sh
          WHERE sh.task_id = t.task_id
          ORDER BY sh.changed_at DESC, sh.history_id DESC
          LIMIT 1
        ) latest_sh ON TRUE
        LEFT JOIN statuses s ON s.status_id = latest_sh.status_id
        WHERE al.executor_id = $1
          ${statusFilter ? 'AND s.status_name = $4' : ''}
        ORDER BY t.priority ASC, t.deadline ASC
        LIMIT $2 OFFSET $3
      `;
      params = statusFilter
        ? [employeeId, limit, offset, statusFilter]
        : [employeeId, limit, offset];
    } else {
      queryText = `
        SELECT t.task_id AS id, t.priority, t.deadline, t.created_at,
               r.request_id, r.subject AS title,
               tc.name AS category_name,
               s.status_name AS status,
               l.building, l.room,
               CONCAT(l.building, ' — ', l.room) AS location_name,
               cu.login AS requester_name,
               al.assigned_at
        FROM tasks t
        JOIN requests r ON r.request_id = t.request_id
        LEFT JOIN users cu ON cu.user_id = r.customer_id
        LEFT JOIN task_categories tc ON tc.category_id = r.category_id
        LEFT JOIN locations l ON l.location_id = r.location_id
        LEFT JOIN LATERAL (
          SELECT sh.status_id
          FROM status_history sh
          WHERE sh.task_id = t.task_id
          ORDER BY sh.changed_at DESC, sh.history_id DESC
          LIMIT 1
        ) latest_sh ON TRUE
        LEFT JOIN statuses s ON s.status_id = latest_sh.status_id
        LEFT JOIN assignment_log al ON al.task_id = t.task_id AND al.unassigned_at IS NULL
        ${statusFilter ? 'WHERE s.status_name = $3' : ''}
        ORDER BY t.priority ASC, t.deadline ASC
        LIMIT $1 OFFSET $2
      `;
      params = statusFilter
        ? [limit, offset, statusFilter]
        : [limit, offset];
    }

    const result = await client.query(queryText, params);
    const countResult = await client.query('SELECT COUNT(*) FROM tasks');
    const total = parseInt(countResult.rows[0].count, 10);

    return res.json({
      data: result.rows,
      pagination: { page, limit, total, pages: Math.ceil(total / limit) },
    });
  } catch (err) {
    next(err);
  }
});

router.get('/all', requireRole('it_head'), async (req, res, next) => {
  try {
    const client = req.dbClient;
    const page = Math.max(1, parseInt(req.query.page, 10) || 1);
    const limit = Math.min(100, Math.max(1, parseInt(req.query.limit, 10) || 20));
    const offset = (page - 1) * limit;

    const result = await client.query(`
      SELECT t.task_id AS id, t.priority, t.deadline, t.created_at,
             r.request_id, r.subject AS title,
             tc.name AS category_name,
             s.status_name AS status,
             al.executor_id,
             al.assignment_type,
             al.assigned_at,
             eu.login AS executor_name,
             cu.login AS requester_name
      FROM tasks t
      JOIN requests r ON r.request_id = t.request_id
      LEFT JOIN users cu ON cu.user_id = r.customer_id
      LEFT JOIN task_categories tc ON tc.category_id = r.category_id
      LEFT JOIN assignment_log al ON al.task_id = t.task_id AND al.unassigned_at IS NULL
      LEFT JOIN employees ee ON ee.employee_id = al.executor_id
      LEFT JOIN users eu ON eu.user_id = ee.user_id
      LEFT JOIN LATERAL (
        SELECT sh.status_id
        FROM status_history sh
        WHERE sh.task_id = t.task_id
        ORDER BY sh.changed_at DESC, sh.history_id DESC
        LIMIT 1
      ) latest_sh ON TRUE
      LEFT JOIN statuses s ON s.status_id = latest_sh.status_id
      ORDER BY t.priority ASC, t.deadline ASC
      LIMIT $1 OFFSET $2
    `, [limit, offset]);

    return res.json({ data: result.rows });
  } catch (err) {
    next(err);
  }
});

router.get('/:id', async (req, res, next) => {
  try {
    const idValidation = validateId(req.params.id);
    if (!idValidation.valid) return res.status(400).json({ error: idValidation.error });

    const client = req.dbClient;
    const taskId = idValidation.value;

    const taskResult = await client.query(`
      SELECT t.task_id AS id, t.priority, t.deadline, t.sla_id, t.created_at,
             r.request_id, r.subject AS title, r.customer_id,
             pgp_sym_decrypt(r.description, current_setting('app.encryption_key')) AS description,
             tc.name AS category_name,
             l.building, l.floor, l.room, l.workplace_description,
             CONCAT(l.building, ' — ', l.room) AS location_name,
             al.executor_id, al.assignment_type, al.assigned_at,
             eu.login AS executor_name,
             cu.login AS requester_name
      FROM tasks t
      JOIN requests r ON r.request_id = t.request_id
      LEFT JOIN users cu ON cu.user_id = r.customer_id
      LEFT JOIN task_categories tc ON tc.category_id = r.category_id
      LEFT JOIN locations l ON l.location_id = r.location_id
      LEFT JOIN assignment_log al ON al.task_id = t.task_id AND al.unassigned_at IS NULL
      LEFT JOIN employees ee ON ee.employee_id = al.executor_id
      LEFT JOIN users eu ON eu.user_id = ee.user_id
      WHERE t.task_id = $1
    `, [taskId]);

    if (taskResult.rows.length === 0) {
      return res.status(404).json({ error: 'Task not found' });
    }

    const shResult = await client.query(`
      SELECT sh.history_id,
             LAG(s.status_name) OVER (ORDER BY sh.changed_at) AS old_status,
             s.status_name AS new_status,
             s.status_name AS status_name,
             sh.changed_by, sh.changed_at, sh.comment
      FROM status_history sh
      JOIN statuses s ON s.status_id = sh.status_id
      WHERE sh.task_id = $1
      ORDER BY sh.changed_at ASC
    `, [taskId]);

    const wlResult = await client.query(`
      SELECT w.work_log_id, w.executor_id,
             pgp_sym_decrypt(w.description, current_setting('app.encryption_key')) AS description,
             w.started_at, w.finished_at
      FROM work_logs w
      WHERE w.task_id = $1
      ORDER BY w.started_at ASC
    `, [taskId]);

    const matResult = await client.query(`
      SELECT ml.materials_log_id, m.material_name, ml.quantity,
             ml.operation_date AS created_at, ml.employee_id
      FROM materials_logs ml
      JOIN materials m ON m.material_id = ml.material_id
      WHERE ml.task_id = $1
      ORDER BY ml.operation_date ASC
    `, [taskId]);

    const qrResult = await client.query(`
      SELECT qr.review_id, qr.reviewer_id, qr.result,
             pgp_sym_decrypt(qr.comment, current_setting('app.encryption_key')) AS comment,
             qr.reviewed_at
      FROM quality_reviews qr
      WHERE qr.task_id = $1
    `, [taskId]);

    const clarResult = await client.query(`
      SELECT cr.clarification_id,
             pgp_sym_decrypt(cr.question, current_setting('app.encryption_key')) AS question,
             pgp_sym_decrypt(cr.answer, current_setting('app.encryption_key')) AS answer,
             cr.requested_at, cr.answered_at
      FROM clarification_requests cr
      WHERE cr.request_id = $1
    `, [taskResult.rows[0].request_id]);

    return res.json({
      task: taskResult.rows[0],
      statusHistory: shResult.rows,
      workLogs: wlResult.rows,
      materials: matResult.rows,
      reviews: qrResult.rows,
      clarifications: clarResult.rows,
    });
  } catch (err) {
    next(err);
  }
});

router.put('/:id/start', requireRole('it_specialist'), async (req, res, next) => {
  try {
    const idValidation = validateId(req.params.id);
    if (!idValidation.valid) return res.status(400).json({ error: idValidation.error });

    const client = req.dbClient;
    const taskId = idValidation.value;

    const current = await getCurrentStatus(client, taskId);
    if (!current || (current.status_name !== 'assigned' && current.status_name !== 'returned')) {
      return res.status(400).json({ error: 'Task must be in "assigned" or "returned" status to start' });
    }

    await setStatus(client, taskId, 'in_progress', req.user.userId,
      current.status_name === 'returned' ? 'Rework started' : 'Work started');

    const taskInfo = await client.query(
      `SELECT r.customer_id, r.subject FROM tasks t JOIN requests r ON r.request_id = t.request_id WHERE t.task_id = $1`, [taskId]
    );
    if (taskInfo.rows.length > 0) {
      await notifyStatusChange(client, taskInfo.rows[0].customer_id, taskId, 'in_progress', taskInfo.rows[0].subject);
    }

    return res.json({ message: 'Task started' });
  } catch (err) {
    next(err);
  }
});

router.post('/:id/work-logs', requireRole('it_specialist'), async (req, res, next) => {
  try {
    const idValidation = validateId(req.params.id);
    if (!idValidation.valid) return res.status(400).json({ error: idValidation.error });

    const validation = validateWorkLog(req.body);
    if (!validation.valid) return res.status(400).json({ error: validation.error });

    const client = req.dbClient;
    const taskId = idValidation.value;
    const { description, finishedAt } = req.body;

    const employeeId = await getEmployeeId(client, req.user.userId);
    if (!employeeId) {
      return res.status(400).json({ error: 'User is not linked to an employee record' });
    }

    const encDesc = await encryptValue(client, description.trim());

    const result = await client.query(`
      INSERT INTO work_logs (task_id, executor_id, description, finished_at)
      VALUES ($1, $2, $3, $4)
      RETURNING work_log_id, started_at
    `, [taskId, employeeId, encDesc, finishedAt || null]);

    return res.status(201).json({
      workLogId: result.rows[0].work_log_id,
      message: 'Work log added',
    });
  } catch (err) {
    next(err);
  }
});

router.put('/:id/resolve', requireRole('it_specialist'), async (req, res, next) => {
  try {
    const idValidation = validateId(req.params.id);
    if (!idValidation.valid) return res.status(400).json({ error: idValidation.error });

    const client = req.dbClient;
    const taskId = idValidation.value;
    const { comment } = req.body || {};

    const current = await getCurrentStatus(client, taskId);
    if (!current || !['in_progress', 'assigned'].includes(current.status_name)) {
      return res.status(400).json({ error: 'Task must be in progress to resolve' });
    }

    await setStatus(client, taskId, 'under_review', req.user.userId, comment || 'Task resolved, pending review');

    const taskInfoResolve = await client.query(
      `SELECT r.subject FROM tasks t JOIN requests r ON r.request_id = t.request_id WHERE t.task_id = $1`, [taskId]
    );
    if (taskInfoResolve.rows.length > 0) {
      await notifyTaskForReview(client, taskId, taskInfoResolve.rows[0].subject);
    }

    return res.json({ message: 'Task sent for review' });
  } catch (err) {
    next(err);
  }
});

router.post('/:id/clarification', requireRole('it_specialist'), async (req, res, next) => {
  try {
    const idValidation = validateId(req.params.id);
    if (!idValidation.valid) return res.status(400).json({ error: idValidation.error });

    const { question } = req.body || {};
    if (!question || typeof question !== 'string' || question.trim().length === 0) {
      return res.status(400).json({ error: 'question is required' });
    }

    const client = req.dbClient;
    const taskId = idValidation.value;

    const taskResult = await client.query(
      'SELECT request_id FROM tasks WHERE task_id = $1', [taskId]
    );
    if (taskResult.rows.length === 0) {
      return res.status(404).json({ error: 'Task not found' });
    }

    const encQuestion = await encryptValue(client, question.trim());

    await client.query(`
      INSERT INTO clarification_requests (request_id, question)
      VALUES ($1, $2)
    `, [taskResult.rows[0].request_id, encQuestion]);

    await setStatus(client, taskId, 'pending_clarification', req.user.userId, 'Clarification requested');

    const reqInfoClar = await client.query(
      `SELECT r.customer_id, r.subject FROM requests r WHERE r.request_id = $1`,
      [taskResult.rows[0].request_id]
    );
    if (reqInfoClar.rows.length > 0) {
      await notifyClarificationRequested(client, reqInfoClar.rows[0].customer_id, taskId, reqInfoClar.rows[0].subject);
    }

    return res.status(201).json({ message: 'Clarification request sent' });
  } catch (err) {
    next(err);
  }
});

router.post('/:id/materials', requireRole('it_specialist'), async (req, res, next) => {
  try {
    const idValidation = validateId(req.params.id);
    if (!idValidation.valid) return res.status(400).json({ error: idValidation.error });

    const validation = validateMaterial(req.body);
    if (!validation.valid) return res.status(400).json({ error: validation.error });

    const client = req.dbClient;
    const taskId = idValidation.value;
    const { materialId, quantity } = req.body;

    const employeeId = await getEmployeeId(client, req.user.userId);
    if (!employeeId) {
      return res.status(400).json({ error: 'User is not linked to an employee record' });
    }

    const matResult = await client.query(
      'SELECT material_quantity FROM materials WHERE material_id = $1', [materialId]
    );
    if (matResult.rows.length === 0) {
      return res.status(404).json({ error: 'Material not found' });
    }
    if (matResult.rows[0].material_quantity < quantity) {
      return res.status(400).json({ error: 'Insufficient material stock' });
    }

    await client.query(
      'UPDATE materials SET material_quantity = material_quantity - $1 WHERE material_id = $2',
      [quantity, materialId]
    );

    await client.query(`
      INSERT INTO materials_logs (task_id, material_id, employee_id, quantity)
      VALUES ($1, $2, $3, $4)
    `, [taskId, materialId, employeeId, quantity]);

    return res.status(201).json({ message: 'Material usage logged' });
  } catch (err) {
    next(err);
  }
});

router.put('/:id/review', requireRole('it_head'), async (req, res, next) => {
  try {
    const idValidation = validateId(req.params.id);
    if (!idValidation.valid) return res.status(400).json({ error: idValidation.error });

    const validation = validateReview(req.body);
    if (!validation.valid) return res.status(400).json({ error: validation.error });

    const client = req.dbClient;
    const taskId = idValidation.value;
    const { result, comment } = req.body;

    const current = await getCurrentStatus(client, taskId);
    if (!current || current.status_name !== 'under_review') {
      return res.status(400).json({ error: 'Task must be under review' });
    }

    let encComment = null;
    if (comment) {
      encComment = await encryptValue(client, comment);
    }

    const reviewerEmployeeId = await getEmployeeId(client, req.user.userId);
    if (!reviewerEmployeeId) {
      return res.status(400).json({ error: 'Reviewer is not linked to an employee record' });
    }

    await client.query(`
      INSERT INTO quality_reviews (task_id, reviewer_id, result, comment)
      VALUES ($1, $2, $3, $4)
    `, [taskId, reviewerEmployeeId, result, encComment]);

    if (result === 'approved') {
      await setStatus(client, taskId, 'closed', req.user.userId, 'Quality review: approved');
    } else {
      await setStatus(client, taskId, 'returned', req.user.userId,
        comment || 'Quality review: rejected, requires rework');
    }

    const assignInfoReview = await client.query(
      `SELECT e.user_id FROM assignment_log al
       JOIN employees e ON e.employee_id = al.executor_id
       WHERE al.task_id = $1 AND al.unassigned_at IS NULL`, [taskId]
    );
    const taskInfoReview = await client.query(
      `SELECT r.customer_id, r.subject FROM tasks t JOIN requests r ON r.request_id = t.request_id WHERE t.task_id = $1`, [taskId]
    );
    if (assignInfoReview.rows.length > 0 && taskInfoReview.rows.length > 0) {
      await notifyReviewResult(client, assignInfoReview.rows[0].user_id, taskId, result, taskInfoReview.rows[0].subject);
    }
    if (result === 'approved' && taskInfoReview.rows.length > 0) {
      await notifyTaskClosed(client, taskInfoReview.rows[0].customer_id, taskId, taskInfoReview.rows[0].subject);
    }

    return res.json({
      message: result === 'approved' ? 'Task approved and closed' : 'Task returned for rework',
    });
  } catch (err) {
    next(err);
  }
});

router.put('/:id/reassign', requireRole('it_head'), async (req, res, next) => {
  try {
    const idValidation = validateId(req.params.id);
    if (!idValidation.valid) return res.status(400).json({ error: idValidation.error });

    const { executorEmployeeId, reason } = req.body || {};
    if (!executorEmployeeId || !Number.isInteger(Number(executorEmployeeId))) {
      return res.status(400).json({ error: 'executorEmployeeId is required' });
    }

    const client = req.dbClient;
    const taskId = idValidation.value;

    const oldAssign = await client.query(
      `SELECT e.user_id FROM assignment_log al
       JOIN employees e ON e.employee_id = al.executor_id
       WHERE al.task_id = $1 AND al.unassigned_at IS NULL`, [taskId]
    );
    const oldSpecialistUserId = oldAssign.rows.length > 0 ? oldAssign.rows[0].user_id : null;

    await manualAssign(client, taskId, Number(executorEmployeeId), req.user.userId, reason || null);

    const current = await getCurrentStatus(client, taskId);
    if (current && current.status_name === 'new') {
      await setStatus(client, taskId, 'assigned', req.user.userId, 'Manually assigned by IT head');
    }

    const newAssign = await client.query(
      `SELECT e.user_id FROM employees e WHERE e.employee_id = $1`, [Number(executorEmployeeId)]
    );
    const taskInfoReassign = await client.query(
      `SELECT r.subject FROM tasks t JOIN requests r ON r.request_id = t.request_id WHERE t.task_id = $1`, [taskId]
    );
    if (newAssign.rows.length > 0 && taskInfoReassign.rows.length > 0) {
      await notifyReassigned(
        client, newAssign.rows[0].user_id, oldSpecialistUserId,
        taskId, taskInfoReassign.rows[0].subject
      );
    }

    return res.json({ message: 'Task reassigned successfully' });
  } catch (err) {
    next(err);
  }
});

module.exports = router;
