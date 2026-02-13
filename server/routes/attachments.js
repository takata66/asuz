const express = require('express');
const router = express.Router();
const path = require('path');
const fs = require('fs');
const authMiddleware = require('../middleware/auth');
const { requireRole } = require('../middleware/rbac');
const { validateId } = require('../validators');
const {
  upload,
  postUploadValidation,
  handleMulterError,
  UPLOAD_DIR,
  MAX_FILES_PER_TASK,
} = require('../middleware/fileUpload');

router.use(authMiddleware);

router.post(
  '/tasks/:taskId/attachments',
  requireRole('customer', 'it_specialist', 'it_head', 'enterprise_admin'),
  upload.single('file'),
  handleMulterError,
  postUploadValidation,
  async (req, res, next) => {
    try {
      const taskId = parseInt(req.params.taskId, 10);
      if (isNaN(taskId) || taskId < 1) {
        // Remove uploaded file if validation fails
        if (req.file) {
          try { fs.unlinkSync(path.join(UPLOAD_DIR, req.file.storedName)); } catch (_) {}
        }
        return res.status(400).json({ error: 'Invalid task ID' });
      }

      if (!req.file) {
        return res.status(400).json({ error: 'No file uploaded' });
      }

      const client = req.dbClient;

      const taskCheck = await client.query(
        'SELECT task_id FROM tasks WHERE task_id = $1',
        [taskId]
      );
      if (taskCheck.rows.length === 0) {
        try { fs.unlinkSync(path.join(UPLOAD_DIR, req.file.storedName)); } catch (_) {}
        return res.status(404).json({ error: 'Task not found or access denied' });
      }

      const countResult = await client.query(
        'SELECT COUNT(*)::int AS cnt FROM task_attachments WHERE task_id = $1',
        [taskId]
      );
      if (countResult.rows[0].cnt >= MAX_FILES_PER_TASK) {
        try { fs.unlinkSync(path.join(UPLOAD_DIR, req.file.storedName)); } catch (_) {}
        return res.status(400).json({
          error: `Maximum ${MAX_FILES_PER_TASK} files per task reached`,
        });
      }
      const result = await client.query(
        `INSERT INTO task_attachments
           (task_id, uploaded_by, original_name, stored_name, mime_type, file_size)
         VALUES ($1, $2, $3, $4, $5, $6)
         RETURNING attachment_id, task_id, original_name, mime_type, file_size, uploaded_at`,
        [
          taskId,
          req.user.userId,
          req.file.sanitizedOriginalName || req.file.originalname,
          req.file.storedName,
          req.file.mimetype,
          req.file.size,
        ]
      );

      return res.status(201).json({
        message: 'File uploaded successfully',
        attachment: result.rows[0],
      });
    } catch (err) {
      if (req.file) {
        try { fs.unlinkSync(path.join(UPLOAD_DIR, req.file.storedName)); } catch (_) {}
      }
      next(err);
    }
  }
);

router.get(
  '/tasks/:taskId/attachments',
  async (req, res, next) => {
    try {
      const taskId = parseInt(req.params.taskId, 10);
      if (isNaN(taskId) || taskId < 1) {
        return res.status(400).json({ error: 'Invalid task ID' });
      }

      const client = req.dbClient;
      const result = await client.query(
        `SELECT attachment_id, task_id, uploaded_by, original_name,
                mime_type, file_size, uploaded_at
         FROM task_attachments
         WHERE task_id = $1
         ORDER BY uploaded_at DESC`,
        [taskId]
      );

      return res.json({ attachments: result.rows });
    } catch (err) {
      next(err);
    }
  }
);

router.get(
  '/attachments/:id',
  async (req, res, next) => {
    try {
      const attachmentId = parseInt(req.params.id, 10);
      if (isNaN(attachmentId) || attachmentId < 1) {
        return res.status(400).json({ error: 'Invalid attachment ID' });
      }

      const client = req.dbClient;
      const result = await client.query(
        `SELECT attachment_id, task_id, original_name, stored_name,
                mime_type, file_size
         FROM task_attachments
         WHERE attachment_id = $1`,
        [attachmentId]
      );

      if (result.rows.length === 0) {
        return res.status(404).json({ error: 'Attachment not found or access denied' });
      }

      const attachment = result.rows[0];
      const filePath = path.join(UPLOAD_DIR, attachment.stored_name);

      if (!fs.existsSync(filePath)) {
        return res.status(404).json({ error: 'File not found on server' });
      }

      res.setHeader('Content-Disposition', `attachment; filename="${encodeURIComponent(attachment.original_name)}"`);
      res.setHeader('Content-Type', attachment.mime_type || 'application/octet-stream');
      res.setHeader('Content-Length', attachment.file_size);

      const fileStream = fs.createReadStream(filePath);
      fileStream.pipe(res);

      fileStream.on('error', (err) => {
        console.error('[Attachments] File stream error:', err.message);
        if (!res.headersSent) {
          res.status(500).json({ error: 'Error reading file' });
        }
      });
    } catch (err) {
      next(err);
    }
  }
);

router.delete(
  '/attachments/:id',
  requireRole('enterprise_admin', 'it_head'),
  async (req, res, next) => {
    try {
      const attachmentId = parseInt(req.params.id, 10);
      if (isNaN(attachmentId) || attachmentId < 1) {
        return res.status(400).json({ error: 'Invalid attachment ID' });
      }

      const client = req.dbClient;
      const result = await client.query(
        'SELECT stored_name FROM task_attachments WHERE attachment_id = $1',
        [attachmentId]
      );

      if (result.rows.length === 0) {
        return res.status(404).json({ error: 'Attachment not found or access denied' });
      }

      const storedName = result.rows[0].stored_name;

      await client.query(
        'DELETE FROM task_attachments WHERE attachment_id = $1',
        [attachmentId]
      );

      const filePath = path.join(UPLOAD_DIR, storedName);
      try {
        if (fs.existsSync(filePath)) {
          fs.unlinkSync(filePath);
        }
      } catch (fsErr) {
        console.error('[Attachments] Error deleting file:', fsErr.message);
      }

      return res.json({ message: 'Attachment deleted successfully' });
    } catch (err) {
      next(err);
    }
  }
);

module.exports = router;
