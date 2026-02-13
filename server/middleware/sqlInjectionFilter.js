const { pool } = require('../db/pool');

// Common SQL injection patterns (case-insensitive)
const SQL_INJECTION_PATTERNS = [
  // Classic injections
  /(\b(UNION)\b\s+\b(ALL\s+)?SELECT\b)/i,
  /(\b(INSERT|UPDATE|DELETE|DROP|ALTER|CREATE|TRUNCATE|EXEC|EXECUTE)\b\s)/i,
  /(\bOR\b\s+[\'\"]?\d+[\'\"]?\s*=\s*[\'\"]?\d+[\'\"]?)/i,        // OR 1=1
  /(\bAND\b\s+[\'\"]?\d+[\'\"]?\s*=\s*[\'\"]?\d+[\'\"]?)/i,        // AND 1=1
  // Comment-based
  /(--|#|\/\*)/,
  // Stacked queries
  /;\s*(SELECT|INSERT|UPDATE|DELETE|DROP|ALTER|CREATE|TRUNCATE)/i,
  // Blind injections
  /(\bWAITFOR\b\s+\bDELAY\b)/i,
  /(\bpg_sleep\b\s*\()/i,
  /(\bSLEEP\b\s*\()/i,
  /(\bBENCHMARK\b\s*\()/i,
  // Information extraction
  /(\bINFORMATION_SCHEMA\b)/i,
  /(\bpg_catalog\b)/i,
  /(\bversion\b\s*\(\))/i,
  /(\bCAST\b\s*\(.*\bAS\b)/i,
  // System commands
  /(\bCOPY\b\s+.*\bTO\b\s+PROGRAM\b)/i,
  /(\blo_import\b|\blo_export\b)/i,
  // Encoding bypass
  /(%27|%22|%3B|%2D%2D)/i,          // URL encoded ', ", ;, --
  // Null byte
  /%00/,
  // String termination
  /(\'\s*\)\s*;)/,
  /(\'\s*;\s*)/,
];

// Fields to skip (these contain legitimate special chars)
const SKIP_FIELDS = new Set(['password', 'newPassword', 'oldPassword']);


function scanValue(value, fieldName) {
  if (SKIP_FIELDS.has(fieldName)) return null;

  if (typeof value === 'string') {
    for (const pattern of SQL_INJECTION_PATTERNS) {
      if (pattern.test(value)) {
        return { field: fieldName, value, pattern: pattern.toString() };
      }
    }
  } else if (typeof value === 'object' && value !== null) {
    for (const [key, val] of Object.entries(value)) {
      const result = scanValue(val, key);
      if (result) return result;
    }
  }
  return null;
}

async function logInjectionAttempt(req, detection) {
  try {
    await pool.query(
      `INSERT INTO security_log (ip, method, url, field, value, pattern, user_agent)
       VALUES ($1, $2, $3, $4, $5, $6, $7)`,
      [
        req.ip || req.connection.remoteAddress,
        req.method,
        req.originalUrl,
        detection.field,
        detection.value.substring(0, 500), // truncate long values
        detection.pattern,
        req.headers['user-agent'] || '',
      ]
    );
  } catch (err) {
    console.error('[SQLi Filter] Failed to log attempt:', err.message);
  }
}

// -----------------------------------------------------------
// sqlInjectionFilter — Express middleware
// -----------------------------------------------------------
function sqlInjectionFilter(req, res, next) {
  // Scan body
  if (req.body) {
    const bodyResult = scanValue(req.body, 'body');
    if (bodyResult) {
      logInjectionAttempt(req, bodyResult);
      return res.status(400).json({ error: 'Invalid input detected' });
    }
  }

  // Scan query params
  if (req.query) {
    const queryResult = scanValue(req.query, 'query');
    if (queryResult) {
      logInjectionAttempt(req, queryResult);
      return res.status(400).json({ error: 'Invalid input detected' });
    }
  }

  // Scan URL params
  if (req.params) {
    const paramsResult = scanValue(req.params, 'params');
    if (paramsResult) {
      logInjectionAttempt(req, paramsResult);
      return res.status(400).json({ error: 'Invalid input detected' });
    }
  }

  next();
}

module.exports = sqlInjectionFilter;
