const { Pool } = require('pg');
require('dotenv').config();

const pool = new Pool({
  host:     process.env.DB_HOST || 'localhost',
  port:     parseInt(process.env.DB_PORT, 10) || 5432,
  database: process.env.DB_NAME || 'asuz_db',
  user:     process.env.DB_USER || 'asuz_app',
  password: process.env.DB_PASSWORD,
  max:      parseInt(process.env.DB_MAX_POOL, 10) || 20,
  idleTimeoutMillis: 30000,
  connectionTimeoutMillis: 5000,
});

pool.on('error', (err) => {
  console.error('[DB Pool] Unexpected error on idle client:', err.message);
});


async function getClient() {
  return pool.connect();
}


async function getAuthenticatedClient(userId, roleName) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await client.query('SELECT set_session_context($1, $2)', [userId, roleName]);
    await client.query('SELECT init_encryption_session($1)', [process.env.ENCRYPTION_MEK]);
    const pgRole = 'role_' + roleName;
    await client.query(`SET LOCAL ROLE ${pgRole}`);
    return client;
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    client.release();
    throw err;
  }
}

async function releaseClient(client, commit = true) {
  try {
    if (commit) {
      await client.query('COMMIT');
    } else {
      await client.query('ROLLBACK');
    }
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
  } finally {
    client.release();
  }
}

async function query(text, params) {
  return pool.query(text, params);
}

module.exports = { pool, getClient, getAuthenticatedClient, releaseClient, query };
