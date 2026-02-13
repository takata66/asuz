const multer = require('multer');
const path = require('path');
const fs = require('fs');
const crypto = require('crypto');


const MAX_FILE_SIZE = parseInt(process.env.MAX_FILE_SIZE, 10) || 10 * 1024 * 1024; // 10 MB
const UPLOAD_DIR = path.resolve(__dirname, '..', process.env.UPLOAD_DIR || '../storage/attachments');
const MAX_FILES_PER_TASK = 10;

// Allowed MIME types
const ALLOWED_MIME_TYPES = new Set([
  'image/jpeg',
  'image/png',
  'image/gif',
  'image/bmp',
  'application/pdf',
  'application/msword',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.ms-excel',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.ms-powerpoint',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'text/plain',
  'application/zip',
  'application/x-rar-compressed',
  'application/x-7z-compressed',
]);

// Dangerous extensions — always blocked
const DANGEROUS_EXTENSIONS = new Set([
  '.exe', '.bat', '.cmd', '.sh', '.ps1', '.psm1', '.psd1',
  '.js', '.jsx', '.ts', '.vbs', '.vbe', '.wsf', '.wsh',
  '.msi', '.msp', '.com', '.scr', '.pif', '.hta',
  '.cpl', '.inf', '.reg', '.dll', '.sys', '.drv',
  '.jar', '.py', '.rb', '.pl', '.php', '.asp', '.aspx',
]);

const MAGIC_BYTES = {
  'image/jpeg':       [Buffer.from([0xFF, 0xD8, 0xFF])],
  'image/png':        [Buffer.from([0x89, 0x50, 0x4E, 0x47])],
  'image/gif':        [Buffer.from('GIF87a'), Buffer.from('GIF89a')],
  'image/bmp':        [Buffer.from([0x42, 0x4D])],
  'application/pdf':  [Buffer.from('%PDF')],
  'application/zip':  [Buffer.from([0x50, 0x4B, 0x03, 0x04])],
  'application/msword': [Buffer.from([0xD0, 0xCF, 0x11, 0xE0])], // OLE compound
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document': [Buffer.from([0x50, 0x4B, 0x03, 0x04])], // ZIP-based
  'application/vnd.ms-excel': [Buffer.from([0xD0, 0xCF, 0x11, 0xE0])],
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': [Buffer.from([0x50, 0x4B, 0x03, 0x04])],
  'application/vnd.ms-powerpoint': [Buffer.from([0xD0, 0xCF, 0x11, 0xE0])],
  'application/vnd.openxmlformats-officedocument.presentationml.presentation': [Buffer.from([0x50, 0x4B, 0x03, 0x04])],
};

function ensureUploadDir() {
  if (!fs.existsSync(UPLOAD_DIR)) {
    fs.mkdirSync(UPLOAD_DIR, { recursive: true });
  }
}
ensureUploadDir();

function sanitizeFilename(originalName) {
  // Remove null bytes
  let name = originalName.replace(/\0/g, '');
  // Remove path separators (prevent directory traversal)
  name = name.replace(/[/\\]/g, '');
  // Remove control characters
  name = name.replace(/[\x00-\x1F\x7F]/g, '');
  // Trim whitespace
  name = name.trim();
  return name;
}

function hasDangerousExtension(filename) {
  const lower = filename.toLowerCase();
  // Check the final extension
  const ext = path.extname(lower);
  if (DANGEROUS_EXTENSIONS.has(ext)) return true;

  // Check for double extensions: split by dots and check each part
  const parts = lower.split('.');
  if (parts.length > 2) {
    for (let i = 1; i < parts.length; i++) {
      const dotExt = '.' + parts[i];
      if (DANGEROUS_EXTENSIONS.has(dotExt)) return true;
    }
  }

  return false;
}

function validateMagicBytes(buffer, mimeType) {
  const signatures = MAGIC_BYTES[mimeType];
  if (!signatures) return true; // no signature check for this type (e.g. text/plain)

  return signatures.some(sig => {
    if (buffer.length < sig.length) return false;
    return buffer.slice(0, sig.length).equals(sig);
  });
}

const storage = multer.diskStorage({
  destination: (req, file, cb) => {
    ensureUploadDir();
    cb(null, UPLOAD_DIR);
  },
  filename: (req, file, cb) => {
    const sanitized = sanitizeFilename(file.originalname);
    const ext = path.extname(sanitized).toLowerCase() || '';
    const uuid = crypto.randomUUID();
    const storedName = uuid + ext;
    // Attach metadata to file object for later use
    file.sanitizedOriginalName = sanitized;
    file.storedName = storedName;
    cb(null, storedName);
  },
});

function fileFilter(req, file, cb) {
  const sanitized = sanitizeFilename(file.originalname);

  // Check dangerous extensions
  if (hasDangerousExtension(sanitized)) {
    return cb(new Error('File type is not allowed (dangerous extension)'), false);
  }

  // Check MIME type whitelist
  if (!ALLOWED_MIME_TYPES.has(file.mimetype)) {
    return cb(new Error(`File type "${file.mimetype}" is not allowed`), false);
  }

  cb(null, true);
}

const upload = multer({
  storage,
  fileFilter,
  limits: {
    fileSize: MAX_FILE_SIZE,
    files: 1, // one file per request
  },
});

function postUploadValidation(req, res, next) {
  if (!req.file) return next();

  const filePath = path.join(UPLOAD_DIR, req.file.storedName);

  try {
    // Read first 16 bytes for magic bytes check
    const fd = fs.openSync(filePath, 'r');
    const buffer = Buffer.alloc(16);
    fs.readSync(fd, buffer, 0, 16, 0);
    fs.closeSync(fd);

    if (!validateMagicBytes(buffer, req.file.mimetype)) {
      // Delete the file — signature mismatch
      fs.unlinkSync(filePath);
      return res.status(400).json({
        error: 'File content does not match declared MIME type',
      });
    }

    next();
  } catch (err) {
    // Clean up on error
    try { fs.unlinkSync(filePath); } catch (_) {}
    next(err);
  }
}

function handleMulterError(err, req, res, next) {
  if (err instanceof multer.MulterError) {
    if (err.code === 'LIMIT_FILE_SIZE') {
      return res.status(400).json({
        error: `File too large. Maximum size: ${MAX_FILE_SIZE / 1024 / 1024} MB`,
      });
    }
    return res.status(400).json({ error: err.message });
  }
  if (err && err.message) {
    return res.status(400).json({ error: err.message });
  }
  next(err);
}

module.exports = {
  upload,
  postUploadValidation,
  handleMulterError,
  UPLOAD_DIR,
  MAX_FILES_PER_TASK,
  sanitizeFilename,
  hasDangerousExtension,
  validateMagicBytes,
};
