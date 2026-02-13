require('dotenv').config();
const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const rateLimit = require('express-rate-limit');


const sqlInjectionFilter = require('./middleware/sqlInjectionFilter');
const errorHandler = require('./middleware/errorHandler');


const authRoutes = require('./routes/auth');
const requestsRoutes = require('./routes/requests');
const tasksRoutes = require('./routes/tasks');
const attachmentsRoutes = require('./routes/attachments');
const adminRoutes = require('./routes/admin');
const reportsRoutes = require('./routes/reports');
const backupRoutes = require('./routes/backup');
const usersRoutes = require('./routes/users');
const notificationsRoutes = require('./routes/notifications');

const { query } = require('./db/pool');

const app = express();
const PORT = parseInt(process.env.PORT, 10) || 3001;

app.use(helmet());

app.use(cors({
  origin: process.env.CORS_ORIGIN || 'http://localhost:3000',
  credentials: true,
}));

app.use(express.json({ limit: '1mb' }));
app.use(express.urlencoded({ extended: false }));

const limiter = rateLimit({
  windowMs: parseInt(process.env.RATE_LIMIT_WINDOW_MS, 10) || 15 * 60 * 1000,
  max: parseInt(process.env.RATE_LIMIT_MAX, 10) || 100,
  message: { error: 'Too many requests, please try again later' },
  standardHeaders: true,
  legacyHeaders: false,
});
app.use('/api/', limiter);

app.use('/api/', sqlInjectionFilter);

app.get('/api/health', async (req, res) => {
  try {
    const result = await query('SELECT NOW() AS server_time, current_database() AS db_name');
    return res.json({
      status: 'ok',
      server_time: result.rows[0].server_time,
      db_name: result.rows[0].db_name,
    });
  } catch (err) {
    return res.status(503).json({ status: 'error', message: 'Database connection failed' });
  }
});

app.use('/api/auth', authRoutes);

app.use('/api/requests', requestsRoutes);

app.use('/api/tasks', tasksRoutes);

app.use('/api', attachmentsRoutes);

app.use('/api', adminRoutes);

app.use('/api/reports', reportsRoutes);

app.use('/api/backup', backupRoutes);

app.use('/api/users', usersRoutes);

app.use('/api/notifications', notificationsRoutes);

app.use('/api/*', (req, res) => {
  res.status(404).json({ error: 'Endpoint not found' });
});

app.use(errorHandler);

if (require.main === module) {
  app.listen(PORT, () => {
    console.log(`[ASUZ] Server running on http://localhost:${PORT}`);
    console.log(`[ASUZ] Environment: ${process.env.NODE_ENV || 'development'}`);
    console.log(`[ASUZ] Health check: http://localhost:${PORT}/api/health`);
  });
}

module.exports = app;
