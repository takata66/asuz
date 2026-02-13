async function autoAssign(client, taskId, categoryId) {
  const result = await client.query(
    'SELECT employee_id, user_id FROM auto_assign_task($1, $2)',
    [taskId, categoryId]
  );

  if (result.rows.length === 0) {
    return null;
  }

  const { employee_id, user_id } = result.rows[0];

  await client.query(`
    INSERT INTO assignment_log (task_id, executor_id, assignment_type, assigned_at)
    VALUES ($1, $2, 'auto', CURRENT_TIMESTAMP)
  `, [taskId, employee_id]);

  return { executorId: employee_id, userId: user_id };
}

async function manualAssign(client, taskId, executorEmployeeId, assignedByUserId, reason) {
  await client.query(`
    UPDATE assignment_log
    SET unassigned_at = CURRENT_TIMESTAMP
    WHERE task_id = $1 AND unassigned_at IS NULL
  `, [taskId]);

  await client.query(`
    INSERT INTO assignment_log (task_id, executor_id, assigned_by, assignment_type, assigned_at, reason)
    VALUES ($1, $2, $3, 'manual', CURRENT_TIMESTAMP, $4)
  `, [taskId, executorEmployeeId, assignedByUserId, reason]);

  return { executorId: executorEmployeeId };
}

module.exports = { autoAssign, manualAssign };
