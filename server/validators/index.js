function validateLogin(body) {
  const { login, password } = body || {};
  if (!login || typeof login !== 'string' || login.trim().length < 3) {
    return { valid: false, error: 'Login must be at least 3 characters' };
  }
  if (!password || typeof password !== 'string' || password.length < 6) {
    return { valid: false, error: 'Password must be at least 6 characters' };
  }
  // Only allow alphanumeric + underscore + dot for login
  if (!/^[a-zA-Z0-9_.]+$/.test(login.trim())) {
    return { valid: false, error: 'Login can contain only letters, digits, underscore, dot' };
  }
  return { valid: true };
}

function validateRequest(body) {
  const { categoryId, locationId, subject } = body || {};
  if (!categoryId || !Number.isInteger(Number(categoryId))) {
    return { valid: false, error: 'categoryId is required (integer)' };
  }
  if (!locationId || !Number.isInteger(Number(locationId))) {
    return { valid: false, error: 'locationId is required (integer)' };
  }
  if (!subject || typeof subject !== 'string' || subject.trim().length < 3) {
    return { valid: false, error: 'subject must be at least 3 characters' };
  }
  return { valid: true };
}

function validateWorkLog(body) {
  const { description } = body || {};
  if (!description || typeof description !== 'string' || description.trim().length === 0) {
    return { valid: false, error: 'description is required' };
  }
  return { valid: true };
}

function validateReview(body) {
  const { result } = body || {};
  const allowedResults = ['approved', 'rejected'];
  if (!result || !allowedResults.includes(result)) {
    return { valid: false, error: 'result must be "approved" or "rejected"' };
  }
  return { valid: true };
}

function validateSlaRule(body) {
  const { categoryId, priorityLevel, maxResponseTimeHours, maxResolutionTimeHours, effectiveFrom } = body || {};
  if (!categoryId || !Number.isInteger(Number(categoryId))) {
    return { valid: false, error: 'categoryId is required (integer)' };
  }
  if (!priorityLevel || !Number.isInteger(Number(priorityLevel)) || priorityLevel < 1 || priorityLevel > 5) {
    return { valid: false, error: 'priorityLevel must be 1-5' };
  }
  if (!maxResponseTimeHours || Number(maxResponseTimeHours) <= 0) {
    return { valid: false, error: 'maxResponseTimeHours must be positive' };
  }
  if (!maxResolutionTimeHours || Number(maxResolutionTimeHours) <= 0) {
    return { valid: false, error: 'maxResolutionTimeHours must be positive' };
  }
  if (!effectiveFrom) {
    return { valid: false, error: 'effectiveFrom date is required' };
  }
  return { valid: true };
}

function validateMaterial(body) {
  const { materialId, quantity } = body || {};
  if (!materialId || !Number.isInteger(Number(materialId))) {
    return { valid: false, error: 'materialId is required (integer)' };
  }
  if (!quantity || !Number.isInteger(Number(quantity)) || Number(quantity) <= 0) {
    return { valid: false, error: 'quantity must be a positive integer' };
  }
  return { valid: true };
}

function validateClarification(body) {
  const { question, answer } = body || {};
  if (!question && !answer) {
    return { valid: false, error: 'question or answer is required' };
  }
  return { valid: true };
}

function validateId(id) {
  const num = Number(id);
  if (!id || !Number.isInteger(num) || num <= 0) {
    return { valid: false, error: 'Invalid ID parameter' };
  }
  return { valid: true, value: num };
}

function validateCreateUser(body) {
  const { login, password, lastName, firstName, email, phone, roleName } = body || {};
  if (!login || typeof login !== 'string' || login.trim().length < 3) {
    return { valid: false, error: 'Login must be at least 3 characters' };
  }
  if (!/^[a-zA-Z0-9_.]+$/.test(login.trim())) {
    return { valid: false, error: 'Login can contain only letters, digits, underscore, dot' };
  }
  if (!password || typeof password !== 'string' || password.length < 6) {
    return { valid: false, error: 'Password must be at least 6 characters' };
  }
  if (!lastName || typeof lastName !== 'string' || lastName.trim().length < 1) {
    return { valid: false, error: 'Last name is required' };
  }
  if (!firstName || typeof firstName !== 'string' || firstName.trim().length < 1) {
    return { valid: false, error: 'First name is required' };
  }
  if (!email || typeof email !== 'string' || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    return { valid: false, error: 'Valid email is required' };
  }
  const allowedRoles = ['customer', 'it_specialist', 'it_head', 'enterprise_admin'];
  if (!roleName || !allowedRoles.includes(roleName)) {
    return { valid: false, error: 'roleName must be one of: ' + allowedRoles.join(', ') };
  }
  return { valid: true };
}

module.exports = {
  validateLogin,
  validateRequest,
  validateWorkLog,
  validateReview,
  validateSlaRule,
  validateMaterial,
  validateClarification,
  validateId,
  validateCreateUser,
};
