const request = require('supertest');
const { Pool } = require('pg');

let pool;

function getPool() {
  if (!pool) {
    pool = new Pool({
      host: process.env.DB_HOST || 'localhost',
      port: parseInt(process.env.DB_PORT, 10) || 5432,
      database: process.env.DB_NAME || 'asuz_db',
      user: 'postgres',
      password: 'moser4424',
      max: 5,
    });
  }
  return pool;
}

async function loginAs(app, login = 'customer1', password = 'Test1234!') {
  const res = await request(app)
    .post('/api/auth/login')
    .send({ login, password });

  if (res.status !== 200) {
    throw new Error(`Login failed for ${login}: ${res.status} ${JSON.stringify(res.body)}`);
  }
  return res.body.token;
}

async function getSecurityLogCount(sinceTimestamp) {
  const p = getPool();
  const result = await p.query(
    'SELECT COUNT(*)::int AS cnt FROM security_log WHERE timestamp >= $1',
    [sinceTimestamp]
  );
  return result.rows[0].cnt;
}

async function getRecentSecurityLogs(limit = 10) {
  const p = getPool();
  const result = await p.query(
    `SELECT log_id, timestamp, ip, method, url, field, 
            SUBSTRING(value, 1, 100) AS value_preview, pattern
     FROM security_log
     ORDER BY log_id DESC LIMIT $1`,
    [limit]
  );
  return result.rows;
}

async function closePool() {
  if (pool) {
    await pool.end();
    pool = null;
  }
}

function generateReport(results) {
  const total = results.length;
  const blocked = results.filter(r => r.blocked).length;
  const leaked = results.filter(r => r.dataLeaked).length;
  const logged = results.filter(r => r.logged).length;

  const byType = {};
  for (const r of results) {
    if (!byType[r.type]) {
      byType[r.type] = { total: 0, blocked: 0, logged: 0 };
    }
    byType[r.type].total++;
    if (r.blocked) byType[r.type].blocked++;
    if (r.logged) byType[r.type].logged++;
  }

  const report = {
    summary: {
      totalVectors: total,
      blocked,
      blockedPercent: ((blocked / total) * 100).toFixed(1) + '%',
      dataLeaked: leaked,
      loggedToSecurityLog: logged,
    },
    byType,
    details: results,
  };

  return report;
}

function checkDataLeakage(responseBody) {
  const bodyStr = typeof responseBody === 'string' 
    ? responseBody 
    : JSON.stringify(responseBody);

  const leakagePatterns = [
    /password_hash/i,
    /\$2[aby]?\$\d{2}\$/,           // bcrypt hash
    /PostgreSQL \d+/i,               // version leak
    /pg_catalog/i,
    /information_schema/i,
    /SQLSTATE/,
    /syntax error at or near/i,
    /ERROR:\s+/,
    /pg_class/i,
    /role_app_service/i,
  ];

  for (const pattern of leakagePatterns) {
    if (pattern.test(bodyStr)) {
      return true;
    }
  }
  return false;
}

module.exports = {
  loginAs,
  getSecurityLogCount,
  getRecentSecurityLogs,
  closePool,
  generateReport,
  checkDataLeakage,
  getPool,
};
