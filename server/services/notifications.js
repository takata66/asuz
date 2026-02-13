

/**
 * Create a notification for a user.
 * @param {object} client - DB client (with transaction)
 * @param {number} userId - recipient user_id
 * @param {number|null} taskId - related task_id (nullable)
 * @param {string} type - notification_type (status_change, assignment, clarification, review, sla_warning)
 * @param {string} message - notification text
 */
async function createNotification(client, userId, taskId, type, message) {
  try {
    await client.query(`
      INSERT INTO notifications (user_id, task_id, notification_type, message)
      VALUES ($1, $2, $3, $4)
    `, [userId, taskId, type, message]);
  } catch (err) {
    console.error('[Notifications] Error creating notification:', err.message);
  }
}

async function notifyRequestCreated(client, customerId, taskId, subject) {
  await createNotification(
    client, customerId, taskId, 'status_change',
    `Ваша заявка "${subject}" зарегистрирована и создана задача #${taskId}.`
  );
}

async function notifyTaskAssigned(client, specialistUserId, taskId, subject) {
  await createNotification(
    client, specialistUserId, taskId, 'assignment',
    `Вам назначена задача #${taskId}: "${subject}".`
  );
}

async function notifyCustomerAssigned(client, customerId, taskId, subject) {
  await createNotification(
    client, customerId, taskId, 'assignment',
    `По вашей заявке "${subject}" назначен исполнитель (задача #${taskId}).`
  );
}

async function notifyStatusChange(client, userId, taskId, statusName, subject) {
  const statusLabels = {
    'new': 'Новая',
    'assigned': 'Назначена',
    'in_progress': 'В работе',
    'pending_clarification': 'Ожидает уточнения',
    'under_review': 'На проверке',
    'returned': 'Возвращена на доработку',
    'closed': 'Закрыта',
  };
  const label = statusLabels[statusName] || statusName;
  await createNotification(
    client, userId, taskId, 'status_change',
    `Статус задачи #${taskId} ("${subject}") изменён на "${label}".`
  );
}

async function notifyClarificationRequested(client, customerId, taskId, subject) {
  await createNotification(
    client, customerId, taskId, 'clarification',
    `По задаче #${taskId} ("${subject}") требуется уточнение. Пожалуйста, предоставьте дополнительные данные.`
  );
}

async function notifyClarificationAnswered(client, specialistUserId, taskId, subject) {
  await createNotification(
    client, specialistUserId, taskId, 'clarification',
    `Заказчик предоставил уточнение по задаче #${taskId} ("${subject}"). Работа может быть продолжена.`
  );
}

async function notifyReviewResult(client, specialistUserId, taskId, result, subject) {
  if (result === 'approved') {
    await createNotification(
      client, specialistUserId, taskId, 'review',
      `Задача #${taskId} ("${subject}") прошла проверку качества и закрыта.`
    );
  } else {
    await createNotification(
      client, specialistUserId, taskId, 'review',
      `Задача #${taskId} ("${subject}") возвращена на доработку по результатам проверки.`
    );
  }
}

async function notifyTaskClosed(client, customerId, taskId, subject) {
  await createNotification(
    client, customerId, taskId, 'status_change',
    `Ваша заявка "${subject}" (задача #${taskId}) выполнена и закрыта.`
  );
}

async function notifyTaskForReview(client, taskId, subject) {
  try {
    const result = await client.query(`
      SELECT u.user_id FROM users u
      JOIN user_roles ur ON ur.user_id = u.user_id
      JOIN roles r ON r.role_id = ur.role_id
      WHERE r.role_name = 'it_head' AND u.is_active = TRUE
    `);
    for (const row of result.rows) {
      await createNotification(
        client, row.user_id, taskId, 'review',
        `Задача #${taskId} ("${subject}") ожидает проверки качества.`
      );
    }
  } catch (err) {
    console.error('[Notifications] Error notifying IT head:', err.message);
  }
}

async function notifyReassigned(client, newSpecialistUserId, oldSpecialistUserId, taskId, subject) {
  await createNotification(
    client, newSpecialistUserId, taskId, 'assignment',
    `Вам переназначена задача #${taskId}: "${subject}".`
  );
  if (oldSpecialistUserId && oldSpecialistUserId !== newSpecialistUserId) {
    await createNotification(
      client, oldSpecialistUserId, taskId, 'assignment',
      `Задача #${taskId} ("${subject}") переназначена другому специалисту.`
    );
  }
}

module.exports = {
  createNotification,
  notifyRequestCreated,
  notifyTaskAssigned,
  notifyCustomerAssigned,
  notifyStatusChange,
  notifyClarificationRequested,
  notifyClarificationAnswered,
  notifyReviewResult,
  notifyTaskClosed,
  notifyTaskForReview,
  notifyReassigned,
};
