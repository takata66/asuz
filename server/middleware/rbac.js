function requireRole(...allowedRoles) {
  return (req, res, next) => {
    if (!req.user || !req.user.roleName) {
      return res.status(403).json({ error: 'Access denied: no role assigned' });
    }

    if (!allowedRoles.includes(req.user.roleName)) {
      return res.status(403).json({
        error: 'Access denied: insufficient privileges',
      });
    }

    next();
  };
}

module.exports = { requireRole };
