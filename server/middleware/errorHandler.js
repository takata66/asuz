function errorHandler(err, req, res, _next) {
  console.error('[Error]', err.stack || err.message);

  // PostgreSQL errors
  if (err.code && err.code.length === 5) {
    // SQLSTATE codes
    switch (err.code) {
      case '23505': // unique_violation
        return res.status(409).json({ error: 'Record already exists' });
      case '23503': // foreign_key_violation
        return res.status(400).json({ error: 'Referenced record not found' });
      case '23502': // not_null_violation
        return res.status(400).json({ error: `Required field missing: ${err.column || 'unknown'}` });
      case '23514': // check_violation
        return res.status(400).json({ error: 'Data validation error' });
      case '42501': // insufficient_privilege (RLS denied)
        return res.status(403).json({ error: 'Access denied' });
      case 'P0001': // raise_exception (custom)
        return res.status(400).json({ error: err.message });
      default:
        break;
    }
  }

  // Application errors with status code
  if (err.statusCode) {
    return res.status(err.statusCode).json({ error: err.message });
  }

  // Generic error
  const isDev = process.env.NODE_ENV === 'development';
  return res.status(500).json({
    error: 'Internal server error',
    ...(isDev && { details: err.message }),
  });
}

module.exports = errorHandler;
