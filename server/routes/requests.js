const express = require('express');
const router = express.Router();
const authMiddleware = require('../middleware/auth');
const { requireRole } = require('../middleware/rbac');
const { validateRequest, validateId } = require('../validators');
const { encryptValue } = require('../services/encryption');
const { autoAssign } = require('../services/autoAssignment');
const {
  notifyRequestCreated, notifyTaskAssigned,
  notifyCustomerAssigned, notifyClarificationAnswered,
  notifyStatusChange,
} = require('../services/notifications');

router.use(authMiddleware);

router.post('/', requireRole('customer'), async (req, res, next) => {
  try {
    const validation = validateRequest(req.body);
    if (!validation.valid) {
      return res.status(400).json({ error: validation.error });
    }

    const { categoryId, locationId, subject, description } = req.body;
    const client = req.dbClient;
    const userId = req.user.userId;

    const slaResult = await client.query(`
      SELECT sla_id, priority_level, max_response_time_hours, max_resolution_time_hours
      FROM sla_rules
      WHERE category_id = $1
        AND effective_from <= CURRENT_DATE
        AND (effective_to IS NULL OR effective_to >= CURRENT_DATE)
      ORDER BY priority_level ASC
      LIMIT 1
    `, [categoryId]);

    if (slaResult.rows.length === 0) {
      return res.status(400).json({ error: 'No active SLA rule for this category' });
    }

    const sla = slaResult.rows[0];

    let encDesc = null;
    if (description) {
      encDesc = await encryptValue(client, description);
    }

    const reqResult = await client.query(`
      INSERT INTO requests (customer_id, category_id, location_id, subject, description)
      VALUES ($1, $2, $3, $4, $5)
      RETURNING request_id, created_at
    `, [userId, categoryId, locationId, subject, encDesc]);

    const request = reqResult.rows[0];

    const taskResult = await client.query(`
      INSERT INTO tasks (request_id, sla_id, priority, deadline)
      VALUES ($1, $2, $3, CURRENT_TIMESTAMP + ($4 || ' hours')::INTERVAL)
      RETURNING task_id
    `, [request.request_id, sla.sla_id, sla.priority_level, sla.max_resolution_time_hours]);

    const task = taskResult.rows[0];

    const newStatusResult = await client.query(
      "SELECT status_id FROM statuses WHERE status_name = 'new'"
    );
    const newStatusId = newStatusResult.rows[0].status_id;

    await client.query(`
      INSERT INTO status_history (task_id, status_id, changed_by)
      VALUES ($1, $2, $3)
    `, [task.task_id, newStatusId, userId]);

    const assignment = await autoAssign(client, task.task_id, categoryId);

    if (assignment) {
      const assignedStatusResult = await client.query(
        "SELECT status_id FROM statuses WHERE status_name = 'assigned'"
      );
      const assignedStatusId = assignedStatusResult.rows[0].status_id;

      await client.query(`
        INSERT INTO status_history (task_id, status_id, changed_by)
        VALUES ($1, $2, $3)
      `, [task.task_id, assignedStatusId, userId]);

      await notifyTaskAssigned(client, assignment.userId, task.task_id, subject);
      await notifyCustomerAssigned(client, userId, task.task_id, subject);
    }

    await notifyRequestCreated(client, userId, task.task_id, subject);

    return res.status(201).json({
      requestId: request.request_id,
      taskId:    task.task_id,
      priority:  sla.priority_level,
      deadline:  task.deadline,
      assigned:  assignment ? true : false,
      message:   assignment
        ? 'Request created and assigned to specialist'
        : 'Request created, awaiting manual assignment',
    });
  } catch (err) {
    next(err);
  }
});

router.get('/', async (req, res, next) => {
  try {
    const page = Math.max(1, parseInt(req.query.page, 10) || 1);
    const limit = Math.min(100, Math.max(1, parseInt(req.query.limit, 10) || 20));
    const offset = (page - 1) * limit;

    const client = req.dbClient;

    const result = await client.query(`
      SELECT r.request_id AS id, r.customer_id, r.category_id, r.location_id,
             r.subject AS title, r.created_at,
             tc.name AS category_name,
             l.building, l.room,
             t.task_id, t.priority, t.deadline,
             COALESCE(s.status_name, 'new') AS status
      FROM requests r
      LEFT JOIN task_categories tc ON tc.category_id = r.category_id
      LEFT JOIN locations l ON l.location_id = r.location_id
      LEFT JOIN tasks t ON t.request_id = r.request_id
      LEFT JOIN LATERAL (
        SELECT sh.status_id
        FROM status_history sh
        WHERE sh.task_id = t.task_id
        ORDER BY sh.changed_at DESC, sh.history_id DESC
        LIMIT 1
      ) latest_sh ON TRUE
      LEFT JOIN statuses s ON s.status_id = latest_sh.status_id
      ORDER BY r.created_at DESC
      LIMIT $1 OFFSET $2
    `, [limit, offset]);

    const countResult = await client.query('SELECT COUNT(*) FROM requests');
    const total = parseInt(countResult.rows[0].count, 10);

    return res.json({
      data: result.rows,
      pagination: { page, limit, total, pages: Math.ceil(total / limit) },
    });
  } catch (err) {
    next(err);
  }
});

router.get('/:id', async (req, res, next) => {
  try {
    const idValidation = validateId(req.params.id);
    if (!idValidation.valid) return res.status(400).json({ error: idValidation.error });

    const client = req.dbClient;
    const requestId = idValidation.value;

    const reqResult = await client.query(`
      SELECT r.request_id AS id, r.customer_id, r.category_id, r.location_id,
             r.subject AS title, r.created_at,
             pgp_sym_decrypt(r.description, current_setting('app.encryption_key')) AS description,
             tc.name AS category_name,
             l.building, l.floor, l.room, l.workplace_description,
             CONCAT(l.building, ' — ', l.room) AS location_name
      FROM requests r
      LEFT JOIN task_categories tc ON tc.category_id = r.category_id
      LEFT JOIN locations l ON l.location_id = r.location_id
      WHERE r.request_id = $1
    `, [requestId]);

    if (reqResult.rows.length === 0) {
      return res.status(404).json({ error: 'Request not found' });
    }

    const request = reqResult.rows[0];

    const taskResult = await client.query(`
      SELECT t.task_id, t.priority, t.deadline, t.sla_id, t.created_at
      FROM tasks t
      WHERE t.request_id = $1
    `, [requestId]);

    let statusHistory = [];
    if (taskResult.rows.length > 0) {
      const taskId = taskResult.rows[0].task_id;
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
      statusHistory = shResult.rows;
    }

    const clarResult = await client.query(`
      SELECT cr.clarification_id,
             pgp_sym_decrypt(cr.question, current_setting('app.encryption_key')) AS question,
             pgp_sym_decrypt(cr.answer, current_setting('app.encryption_key')) AS answer,
             cr.requested_at, cr.answered_at
      FROM clarification_requests cr
      WHERE cr.request_id = $1
      ORDER BY cr.requested_at ASC
    `, [requestId]);

    return res.json({
      request,
      task: taskResult.rows[0] || null,
      statusHistory,
      clarifications: clarResult.rows,
    });
  } catch (err) {
    next(err);
  }
});

router.put('/:id/clarification', requireRole('customer'), async (req, res, next) => {
  try {
    const idValidation = validateId(req.params.id);
    if (!idValidation.valid) return res.status(400).json({ error: idValidation.error });

    const { answer } = req.body || {};
    if (!answer || typeof answer !== 'string' || answer.trim().length === 0) {
      return res.status(400).json({ error: 'answer is required' });
    }

    const client = req.dbClient;
    const requestId = idValidation.value;

    const clarResult = await client.query(`
      SELECT clarification_id
      FROM clarification_requests
      WHERE request_id = $1 AND answered_at IS NULL
      ORDER BY requested_at DESC
      LIMIT 1
    `, [requestId]);

    if (clarResult.rows.length === 0) {
      return res.status(404).json({ error: 'No pending clarification found' });
    }

    const encAnswer = await encryptValue(client, answer.trim());
    await client.query(`
      UPDATE clarification_requests
      SET answer = $1, answered_at = CURRENT_TIMESTAMP
      WHERE clarification_id = $2
    `, [encAnswer, clarResult.rows[0].clarification_id]);

    const taskResult = await client.query(
      'SELECT task_id FROM tasks WHERE request_id = $1', [requestId]
    );
    if (taskResult.rows.length > 0) {
      const taskId = taskResult.rows[0].task_id;
      const inProgressStatus = await client.query(
        "SELECT status_id FROM statuses WHERE status_name = 'in_progress'"
      );
      if (inProgressStatus.rows.length > 0) {
        await client.query(`
          INSERT INTO status_history (task_id, status_id, changed_by, comment)
          VALUES ($1, $2, $3, 'Clarification provided by customer')
        `, [taskId, inProgressStatus.rows[0].status_id, req.user.userId]);
      }

      const assignResult = await client.query(
        `SELECT e.user_id FROM assignment_log al
         JOIN employees e ON e.employee_id = al.executor_id
         WHERE al.task_id = $1 AND al.unassigned_at IS NULL`, [taskId]
      );
      if (assignResult.rows.length > 0) {
        const reqInfo = await client.query('SELECT r.subject FROM requests r WHERE r.request_id = $1', [requestId]);
        const subj = reqInfo.rows[0]?.subject || '';
        await notifyClarificationAnswered(client, assignResult.rows[0].user_id, taskId, subj);
      }
    }

    return res.json({ message: 'Clarification answer submitted' });
  } catch (err) {
    next(err);
  }
});

// Cancel request (customer only, before work starts)
router.post('/:id/cancel', requireRole('customer'), async (req, res, next) => {
  try {
    const idValidation = validateId(req.params.id);
    if (!idValidation.valid) return res.status(400).json({ error: idValidation.error });

    const client = req.dbClient;
    const requestId = idValidation.value;
    const userId = req.user.userId;

    // Verify ownership
    const reqResult = await client.query(
      'SELECT customer_id FROM requests WHERE request_id = $1', [requestId]
    );
    if (reqResult.rows.length === 0) {
      return res.status(404).json({ error: 'Request not found' });
    }
    if (reqResult.rows[0].customer_id !== userId) {
      return res.status(403).json({ error: 'You can only cancel your own requests' });
    }

    // Get task and current status
    const taskResult = await client.query(
      'SELECT task_id FROM tasks WHERE request_id = $1', [requestId]
    );
    if (taskResult.rows.length === 0) {
      return res.status(400).json({ error: 'No task found for this request' });
    }
    const taskId = taskResult.rows[0].task_id;

    const statusResult = await client.query(`
      SELECT s.status_name
      FROM status_history sh
      JOIN statuses s ON s.status_id = sh.status_id
      WHERE sh.task_id = $1
      ORDER BY sh.changed_at DESC, sh.history_id DESC
      LIMIT 1
    `, [taskId]);

    const currentStatus = statusResult.rows[0]?.status_name || 'new';

    // Only allow cancellation if not yet in progress
    const allowedStatuses = ['new', 'assigned'];
    if (!allowedStatuses.includes(currentStatus)) {
      return res.status(400).json({
        error: 'Заявку можно отменить только до начала выполнения (статус: новая или назначена)'
      });
    }

    // Set status to cancelled
    const cancelledStatus = await client.query(
      "SELECT status_id FROM statuses WHERE status_name = 'cancelled'"
    );
    if (cancelledStatus.rows.length === 0) {
      return res.status(500).json({ error: 'Cancelled status not found in database' });
    }

    await client.query(`
      INSERT INTO status_history (task_id, status_id, changed_by, comment)
      VALUES ($1, $2, $3, 'Заявка отменена заказчиком')
    `, [taskId, cancelledStatus.rows[0].status_id, userId]);

    // Unassign specialist if assigned
    await client.query(`
      UPDATE assignment_log SET unassigned_at = CURRENT_TIMESTAMP
      WHERE task_id = $1 AND unassigned_at IS NULL
    `, [taskId]);

    return res.json({ message: 'Заявка успешно отменена' });
  } catch (err) {
    next(err);
  }
});

module.exports = router;
