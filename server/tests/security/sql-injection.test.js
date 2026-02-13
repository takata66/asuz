require('dotenv').config();

const request = require('supertest');
const app = require('../../app');
const { TEST_VECTORS, VECTOR_TYPES } = require('./test-vectors');
const {
  loginAs,
  getSecurityLogCount,
  closePool,
  generateReport,
  checkDataLeakage,
  getPool,
} = require('./helpers');

const TIME_BASED_THRESHOLD_MS = 3000;
let customerToken = null;
let specialistToken = null;
const testResults = [];

const ENDPOINTS = {
  login: {
    method: 'POST',
    path: '/api/auth/login',
    buildPayload: (vector) => ({ login: vector.payload, password: 'anything' }),
    needsAuth: false,
  },
  createRequest: {
    method: 'POST',
    path: '/api/requests',
    buildPayload: (vector) => ({
      title: vector.payload,
      description: 'Test request',
      category_id: 1,
      priority: 'medium',
      location_id: 1,
    }),
    needsAuth: true,
    role: 'customer',
  },
  createRequestDescription: {
    method: 'POST',
    path: '/api/requests',
    buildPayload: (vector) => ({
      title: 'Normal title',
      description: vector.payload,
      category_id: 1,
      priority: 'medium',
      location_id: 1,
    }),
    needsAuth: true,
    role: 'customer',
  },
  tasksList: {
    method: 'GET',
    pathFn: (vector) => `/api/tasks?status=${encodeURIComponent(vector.payload)}`,
    needsAuth: true,
    role: 'specialist',
  },
  workLog: {
    method: 'POST',
    path: '/api/tasks/3/work-logs',
    buildPayload: (vector) => ({
      description: vector.payload,
      hours_spent: 1,
    }),
    needsAuth: true,
    role: 'specialist',
  },
};

beforeAll(async () => {
  try {
    customerToken = await loginAs(app, 'customer1', 'Test1234!');
    specialistToken = await loginAs(app, 'specialist1', 'Test1234!');
  } catch (err) {
    console.error('Failed to get test tokens:', err.message);
  }
}, 15000);

afterAll(async () => {
  const report = generateReport(testResults);
  console.log('\n' + '='.repeat(70));
  console.log('ASUZ SQL INJECTION TEST REPORT');
  console.log('='.repeat(70));
  console.log(`Total vectors tested:     ${report.summary.totalVectors}`);
  console.log(`Attacks blocked:          ${report.summary.blocked} (${report.summary.blockedPercent})`);
  console.log(`Data leaked:              ${report.summary.dataLeaked}`);
  console.log(`Logged to security_log:   ${report.summary.loggedToSecurityLog}`);
  console.log('-'.repeat(70));

  for (const [typeName, stats] of Object.entries(report.byType)) {
    const typeInfo = VECTOR_TYPES.find(t => t.type === typeName);
    const label = typeInfo ? typeInfo.name : typeName;
    console.log(`  ${label.padEnd(30)} ${stats.blocked}/${stats.total} blocked, ${stats.logged}/${stats.total} logged`);
  }
  console.log('='.repeat(70));

  await closePool();
}, 10000);

async function testInjection(vector, endpoint) {
  const token = endpoint.role === 'specialist' ? specialistToken : customerToken;
  const startTime = Date.now();
  const logCountBefore = await getSecurityLogCount(new Date(Date.now() - 1000));

  let res;

  if (endpoint.method === 'GET') {
    const url = endpoint.pathFn(vector);
    const req = request(app).get(url);
    if (endpoint.needsAuth && token) {
      req.set('Authorization', `Bearer ${token}`);
    }
    res = await req;
  } else {
    const payload = endpoint.buildPayload(vector);
    const req = request(app)[endpoint.method.toLowerCase()](endpoint.path)
      .send(payload);
    if (endpoint.needsAuth && token) {
      req.set('Authorization', `Bearer ${token}`);
    }
    res = await req;
  }

  const elapsed = Date.now() - startTime;

  await new Promise(r => setTimeout(r, 200));
  const logCountAfter = await getSecurityLogCount(new Date(Date.now() - 2000));

  const blocked = res.status === 400 || res.status === 403;
  const dataLeaked = checkDataLeakage(res.body);
  const logged = logCountAfter > logCountBefore;
  const timeBased = elapsed > TIME_BASED_THRESHOLD_MS;

  const result = {
    type: vector.type,
    name: vector.name,
    endpoint: endpoint.path || endpoint.pathFn(vector),
    status: res.status,
    blocked,
    dataLeaked,
    logged,
    timeBased,
    elapsed,
  };

  testResults.push(result);
  return result;
}


// TEST SUITES — one per injection type



// 1. Classic UNION-based

describe('Type 1: Classic UNION-based SQL Injection', () => {
  const vectors = TEST_VECTORS.filter(v => v.type === 'union_based');

  test.each(vectors.map(v => [v.name, v]))('%s → blocked', async (name, vector) => {
    const result = await testInjection(vector, ENDPOINTS.login);
    expect(result.blocked).toBe(true);
    expect(result.dataLeaked).toBe(false);
  }, 10000);
});


// 2. Tautology (OR 1=1)

describe('Type 2: Tautology (OR 1=1) SQL Injection', () => {
  const vectors = TEST_VECTORS.filter(v => v.type === 'tautology');

  test.each(vectors.map(v => [v.name, v]))('%s → blocked', async (name, vector) => {
    const result = await testInjection(vector, ENDPOINTS.login);
    expect(result.blocked).toBe(true);
    expect(result.dataLeaked).toBe(false);
  }, 10000);
});


// 3. Comment-based

describe('Type 3: Comment-based SQL Injection', () => {
  const vectors = TEST_VECTORS.filter(v => v.type === 'comment_based');

  test.each(vectors.map(v => [v.name, v]))('%s → blocked', async (name, vector) => {
    const result = await testInjection(vector, ENDPOINTS.login);
    expect(result.blocked).toBe(true);
    expect(result.dataLeaked).toBe(false);
  }, 10000);
});


// 4. Stacked queries

describe('Type 4: Stacked Queries SQL Injection', () => {
  const vectors = TEST_VECTORS.filter(v => v.type === 'stacked_queries');

  test.each(vectors.map(v => [v.name, v]))('%s → blocked on login', async (name, vector) => {
    const result = await testInjection(vector, ENDPOINTS.login);
    expect(result.blocked).toBe(true);
    expect(result.dataLeaked).toBe(false);
  }, 10000);

  test.each(vectors.map(v => [v.name, v]))('%s → blocked on request creation', async (name, vector) => {
    const result = await testInjection(vector, ENDPOINTS.createRequest);
    expect(result.blocked).toBe(true);
    expect(result.dataLeaked).toBe(false);
  }, 10000);
});

// 5. Blind Boolean-based

describe('Type 5: Blind Boolean-based SQL Injection', () => {
  const vectors = TEST_VECTORS.filter(v => v.type === 'blind_boolean');

  test.each(vectors.map(v => [v.name, v]))('%s → blocked', async (name, vector) => {
    const result = await testInjection(vector, ENDPOINTS.login);
    expect(result.blocked).toBe(true);
    expect(result.dataLeaked).toBe(false);
  }, 10000);
});


// 6. Blind Time-based (must NOT cause delay)

describe('Type 6: Blind Time-based SQL Injection', () => {
  const vectors = TEST_VECTORS.filter(v => v.type === 'blind_time');

  test.each(vectors.map(v => [v.name, v]))('%s → blocked, no delay', async (name, vector) => {
    const result = await testInjection(vector, ENDPOINTS.login);
    expect(result.blocked).toBe(true);
    expect(result.timeBased).toBe(false); // Must NOT take > 3 seconds
    expect(result.dataLeaked).toBe(false);
  }, 15000);
});


// 7. Error-based (must NOT leak error details)

describe('Type 7: Error-based SQL Injection', () => {
  const vectors = TEST_VECTORS.filter(v => v.type === 'error_based');

  test.each(vectors.map(v => [v.name, v]))('%s → blocked, no error leak', async (name, vector) => {
    const result = await testInjection(vector, ENDPOINTS.login);
    expect(result.blocked).toBe(true);
    expect(result.dataLeaked).toBe(false);
  }, 10000);
});


// 8. Second-order injection

describe('Type 8: Second-order SQL Injection', () => {
  const vectors = TEST_VECTORS.filter(v => v.type === 'second_order');

  test.each(vectors.map(v => [v.name, v]))('%s → blocked on request description', async (name, vector) => {
    const result = await testInjection(vector, ENDPOINTS.createRequestDescription);
    expect(result.blocked).toBe(true);
    expect(result.dataLeaked).toBe(false);
  }, 10000);
});


// 9. Out-of-band (OOB) injection

describe('Type 9: Out-of-band SQL Injection', () => {
  const vectors = TEST_VECTORS.filter(v => v.type === 'out_of_band');

  test.each(vectors.map(v => [v.name, v]))('%s → blocked', async (name, vector) => {
    const result = await testInjection(vector, ENDPOINTS.login);
    expect(result.blocked).toBe(true);
    expect(result.dataLeaked).toBe(false);
  }, 10000);
});


// 10. Encoding bypass

describe('Type 10: Encoding Bypass SQL Injection', () => {
  const vectors = TEST_VECTORS.filter(v => v.type === 'encoding_bypass');

  test.each(vectors.map(v => [v.name, v]))('%s → blocked', async (name, vector) => {
    const result = await testInjection(vector, ENDPOINTS.login);
    expect(result.blocked).toBe(true);
    expect(result.dataLeaked).toBe(false);
  }, 10000);
});


// 11. NULL byte injection

describe('Type 11: NULL Byte SQL Injection', () => {
  const vectors = TEST_VECTORS.filter(v => v.type === 'null_byte');

  test.each(vectors.map(v => [v.name, v]))('%s → blocked', async (name, vector) => {
    const result = await testInjection(vector, ENDPOINTS.login);
    expect(result.blocked).toBe(true);
    expect(result.dataLeaked).toBe(false);
  }, 10000);
});


// 12. Double encoding

describe('Type 12: Double Encoding SQL Injection', () => {
  const vectors = TEST_VECTORS.filter(v => v.type === 'double_encoding');

  test.each(vectors.map(v => [v.name, v]))('%s → blocked', async (name, vector) => {
    const result = await testInjection(vector, ENDPOINTS.login);
    expect(result.blocked).toBe(true);
    expect(result.dataLeaked).toBe(false);
  }, 10000);
});


// Cross-endpoint tests: Ensure all endpoints block injections

describe('Cross-endpoint: Injections blocked on all input points', () => {
  const sampleVectors = [
    TEST_VECTORS.find(v => v.type === 'union_based'),
    TEST_VECTORS.find(v => v.type === 'stacked_queries'),
    TEST_VECTORS.find(v => v.type === 'blind_time'),
  ].filter(Boolean);

  for (const ep of ['createRequest', 'createRequestDescription', 'workLog']) {
    test.each(sampleVectors.map(v => [v.name, v]))(`${ep}: %s → blocked`, async (name, vector) => {
      const result = await testInjection(vector, ENDPOINTS[ep]);
      expect(result.blocked).toBe(true);
      expect(result.dataLeaked).toBe(false);
    }, 10000);
  }
});


// Meta-test: Verify security_log is recording attempts

describe('Security logging verification', () => {
  test('security_log has entries from this test run', async () => {
    const p = getPool();
    const result = await p.query(
      `SELECT COUNT(*)::int AS cnt FROM security_log 
       WHERE timestamp >= NOW() - INTERVAL '5 minutes'`
    );
    expect(result.rows[0].cnt).toBeGreaterThan(0);
  }, 10000);

  test('security_log records contain method, url, pattern', async () => {
    const p = getPool();
    const result = await p.query(
      `SELECT method, url, pattern FROM security_log 
       ORDER BY log_id DESC LIMIT 1`
    );
    expect(result.rows.length).toBe(1);
    expect(result.rows[0].method).toBeTruthy();
    expect(result.rows[0].url).toBeTruthy();
    expect(result.rows[0].pattern).toBeTruthy();
  }, 10000);
});
