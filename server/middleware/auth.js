const { getClient, getAuthenticatedClient, releaseClient } = require('../db/pool');

function authMiddleware(req, res, next) {
  const authHeader = req.headers.authorization;
  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    return res.status(401).json({ error: 'Authorization token required' });
  }

  const token = authHeader.slice(7).trim();
  if (!token) {
    return res.status(401).json({ error: 'Authorization token required' });
  }


  req.sessionToken = token;

  let validationClient;
  getClient()
    .then(async (client) => {
      validationClient = client;
      const result = await client.query(
        'SELECT * FROM validate_session($1)',
        [token]
      );
      client.release();
      validationClient = null;

      const session = result.rows[0];
      if (!session || !session.is_valid) {
        return res.status(401).json({ error: 'Invalid or expired session' });
      }

      const authClient = await getAuthenticatedClient(
        session.user_id,
        session.role_name
      );

      req.dbClient = authClient;
      req.user = {
        userId:   session.user_id,
        login:    session.login,
        roleName: session.role_name,
      };

      res.on('finish', () => {
        releaseClient(authClient, true).catch((err) => {
          console.error('[Auth] Error releasing client:', err.message);
        });
      });

      res.on('close', () => {
        if (!res.writableFinished) {
          releaseClient(authClient, false).catch(() => {});
        }
      });

      next();
    })
    .catch((err) => {
      if (validationClient) {
        validationClient.release();
      }
      console.error('[Auth] Middleware error:', err.message);
      return res.status(500).json({ error: 'Authentication service error' });
    });
}

module.exports = authMiddleware;
