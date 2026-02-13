const express = require('express');
const router = express.Router();
const authMiddleware = require('../middleware/auth');
const { requireRole } = require('../middleware/rbac');

router.use(authMiddleware);

router.get('/kpi', requireRole('it_head', 'enterprise_admin'), async (req, res, next) => {
  try {
    const client = req.dbClient;
    const from = req.query.from || '2026-01-01';
    const to = req.query.to || '2099-12-31';

    const totalResult = await client.query(`
      SELECT COUNT(*) AS total_tasks
      FROM tasks t
      WHERE t.created_at >= $1::DATE AND t.created_at <= $2::DATE + INTERVAL '1 day'
    `, [from, to]);

    const byStatusResult = await client.query(`
      SELECT s.status_name, COUNT(*) AS count
      FROM tasks t
      JOIN LATERAL (
        SELECT sh.status_id
        FROM status_history sh
        WHERE sh.task_id = t.task_id
        ORDER BY sh.changed_at DESC, sh.history_id DESC
        LIMIT 1
      ) latest_sh ON TRUE
      JOIN statuses s ON s.status_id = latest_sh.status_id
      WHERE t.created_at >= $1::DATE AND t.created_at <= $2::DATE + INTERVAL '1 day'
      GROUP BY s.status_name
      ORDER BY count DESC
    `, [from, to]);

    const avgTimeResult = await client.query(`
      SELECT ROUND(AVG(
        EXTRACT(EPOCH FROM (closed_at - created_at)) / 3600
      ), 1) AS avg_resolution_hours
      FROM (
        SELECT t.task_id, t.created_at,
               (SELECT sh.changed_at
                FROM status_history sh
                JOIN statuses s ON s.status_id = sh.status_id
                WHERE sh.task_id = t.task_id AND s.status_name = 'closed'
                ORDER BY sh.changed_at DESC LIMIT 1
               ) AS closed_at
        FROM tasks t
        WHERE t.created_at >= $1::DATE AND t.created_at <= $2::DATE + INTERVAL '1 day'
      ) sub
      WHERE closed_at IS NOT NULL
    `, [from, to]);

    const slaViolationsResult = await client.query(`
      SELECT COUNT(*) AS sla_violations
      FROM tasks t
      JOIN LATERAL (
        SELECT sh.changed_at
        FROM status_history sh
        JOIN statuses s ON s.status_id = sh.status_id
        WHERE sh.task_id = t.task_id AND s.status_name = 'closed'
        ORDER BY sh.changed_at DESC LIMIT 1
      ) closed ON TRUE
      WHERE t.created_at >= $1::DATE AND t.created_at <= $2::DATE + INTERVAL '1 day'
        AND closed.changed_at > t.deadline
    `, [from, to]);

    const overdueResult = await client.query(`
      SELECT COUNT(*) AS overdue_tasks
      FROM tasks t
      JOIN LATERAL (
        SELECT sh.status_id
        FROM status_history sh
        WHERE sh.task_id = t.task_id
        ORDER BY sh.changed_at DESC, sh.history_id DESC
        LIMIT 1
      ) latest_sh ON TRUE
      JOIN statuses s ON s.status_id = latest_sh.status_id
      WHERE t.deadline < CURRENT_TIMESTAMP
        AND s.status_name != 'closed'
    `);

    const specialistKpi = await client.query(`
      SELECT u.login AS specialist_name,
             COUNT(al.task_id) AS total_tasks,
             COUNT(al.task_id) FILTER (WHERE s.status_name = 'closed') AS completed_tasks,
             ROUND(AVG(
               CASE WHEN s.status_name = 'closed' THEN
                 EXTRACT(EPOCH FROM (closed_sh.changed_at - t.created_at)) / 3600
               END
             )::NUMERIC, 1) AS avg_resolution_hours
      FROM employees e
      JOIN users u ON u.user_id = e.user_id
      JOIN user_roles ur ON ur.user_id = e.user_id
      JOIN roles ro ON ro.role_id = ur.role_id AND ro.role_name = 'it_specialist'
      LEFT JOIN assignment_log al ON al.executor_id = e.employee_id
      LEFT JOIN tasks t ON t.task_id = al.task_id
        AND t.created_at >= $1::DATE AND t.created_at <= $2::DATE + INTERVAL '1 day'
      LEFT JOIN LATERAL (
        SELECT sh.status_id
        FROM status_history sh
        WHERE sh.task_id = t.task_id
        ORDER BY sh.changed_at DESC, sh.history_id DESC
        LIMIT 1
      ) latest ON TRUE
      LEFT JOIN statuses s ON s.status_id = latest.status_id
      LEFT JOIN LATERAL (
        SELECT sh.changed_at
        FROM status_history sh
        JOIN statuses ss ON ss.status_id = sh.status_id
        WHERE sh.task_id = t.task_id AND ss.status_name = 'closed'
        ORDER BY sh.changed_at DESC LIMIT 1
      ) closed_sh ON TRUE
      GROUP BY u.login
      ORDER BY total_tasks DESC
    `, [from, to]);

    return res.json({
      period: { from, to },
      totalTasks: parseInt(totalResult.rows[0].total_tasks, 10),
      byStatus: byStatusResult.rows,
      avgResolutionHours: parseFloat(avgTimeResult.rows[0].avg_resolution_hours) || 0,
      slaViolations: parseInt(slaViolationsResult.rows[0].sla_violations, 10),
      overdueTasks: parseInt(overdueResult.rows[0].overdue_tasks, 10),
      specialists: specialistKpi.rows,
    });
  } catch (err) {
    next(err);
  }
});

router.get('/sla', requireRole('it_head', 'enterprise_admin'), async (req, res, next) => {
  try {
    const client = req.dbClient;

    const result = await client.query(`
      SELECT tc.name AS category_name,
             sr.priority_level AS priority,
             sr.max_resolution_time_hours AS resolution_time_hours,
             COUNT(*) AS total,
             SUM(CASE WHEN closed.changed_at <= t.deadline THEN 1 ELSE 0 END) AS met,
             SUM(CASE WHEN closed.changed_at > t.deadline THEN 1 ELSE 0 END) AS violated,
             ROUND(
               100.0 * SUM(CASE WHEN closed.changed_at <= t.deadline THEN 1 ELSE 0 END) / NULLIF(COUNT(*), 0),
               1
             ) AS compliance_percent
      FROM tasks t
      JOIN requests r ON r.request_id = t.request_id
      LEFT JOIN task_categories tc ON tc.category_id = r.category_id
      LEFT JOIN sla_rules sr ON sr.sla_id = t.sla_id
      LEFT JOIN LATERAL (
        SELECT sh.changed_at
        FROM status_history sh
        JOIN statuses s ON s.status_id = sh.status_id
        WHERE sh.task_id = t.task_id AND s.status_name = 'closed'
        ORDER BY sh.changed_at DESC LIMIT 1
      ) closed ON TRUE
      WHERE closed.changed_at IS NOT NULL
      GROUP BY tc.name, sr.priority_level, sr.max_resolution_time_hours
      ORDER BY compliance_percent ASC NULLS LAST
    `);

    return res.json({ data: result.rows });
  } catch (err) {
    next(err);
  }
});

router.get('/workload', requireRole('it_head'), async (req, res, next) => {
  try {
    const client = req.dbClient;

    const result = await client.query(`
      SELECT e.employee_id,
             u.login AS specialist_name,
             COUNT(al.task_id) FILTER (
               WHERE s.status_name IS NULL OR s.status_name != 'closed'
             ) AS active_tasks,
             COUNT(al.task_id) FILTER (
               WHERE s.status_name = 'closed'
             ) AS completed_tasks,
             SUM(CASE WHEN t.deadline < CURRENT_TIMESTAMP AND (s.status_name IS NULL OR s.status_name != 'closed') THEN 1 ELSE 0 END) AS overdue
      FROM employees e
      JOIN users u ON u.user_id = e.user_id
      JOIN user_roles ur ON ur.user_id = e.user_id
      JOIN roles ro ON ro.role_id = ur.role_id AND ro.role_name = 'it_specialist'
      LEFT JOIN assignment_log al ON al.executor_id = e.employee_id
      LEFT JOIN tasks t ON t.task_id = al.task_id
      LEFT JOIN LATERAL (
        SELECT sh.status_id
        FROM status_history sh
        WHERE sh.task_id = t.task_id
        ORDER BY sh.changed_at DESC, sh.history_id DESC
        LIMIT 1
      ) latest_sh ON TRUE
      LEFT JOIN statuses s ON s.status_id = latest_sh.status_id
      GROUP BY e.employee_id, u.login
      ORDER BY active_tasks DESC
    `);

    return res.json({ data: result.rows });
  } catch (err) {
    next(err);
  }
});

router.get('/audit', requireRole('it_head'), async (req, res, next) => {
  try {
    const client = req.dbClient;
    const { table, operation, from, to } = req.query;
    const limit = Math.min(500, Math.max(1, parseInt(req.query.limit, 10) || 50));

    let whereConditions = [];
    let params = [];
    let idx = 1;

    if (table) {
      whereConditions.push(`table_name = $${idx++}`);
      params.push(table);
    }
    if (operation) {
      whereConditions.push(`operation = $${idx++}`);
      params.push(operation.toUpperCase());
    }
    if (from) {
      whereConditions.push(`changed_at >= $${idx++}::TIMESTAMPTZ`);
      params.push(from);
    }
    if (to) {
      whereConditions.push(`changed_at <= $${idx++}::TIMESTAMPTZ`);
      params.push(to);
    }

    const whereClause = whereConditions.length > 0
      ? 'WHERE ' + whereConditions.join(' AND ')
      : '';

    params.push(limit);
    const result = await client.query(`
      SELECT a.audit_id, a.table_name,
             a.operation AS action_type,
             a.row_id AS record_id,
             a.old_data, a.new_data,
             COALESCE(u.login, a.changed_by::TEXT) AS username,
             a.changed_at AS action_timestamp,
             a.ip_address
      FROM audit_log a
      LEFT JOIN users u ON u.user_id = a.changed_by
      ${whereClause}
      ORDER BY a.changed_at DESC
      LIMIT $${idx}
    `, params);

    return res.json({ data: result.rows });
  } catch (err) {
    next(err);
  }
});

router.get('/security', requireRole('it_head'), async (req, res, next) => {
  try {
    const client = req.dbClient;
    const limit = Math.min(500, Math.max(1, parseInt(req.query.limit, 10) || 50));

    const result = await client.query(`
      SELECT log_id,
             timestamp AS event_timestamp,
             'sql_injection' AS event_type,
             ip AS ip_address,
             CONCAT(method, ' ', url, ' — field: ', field) AS description,
             TRUE AS blocked,
             method, url, field, value, pattern, user_agent
      FROM security_log
      ORDER BY timestamp DESC
      LIMIT $1
    `, [limit]);

    return res.json({ data: result.rows });
  } catch (err) {
    next(err);
  }
});

module.exports = router;
