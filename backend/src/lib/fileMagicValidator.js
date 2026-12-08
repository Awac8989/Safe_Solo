const fs = require('fs');

const DANGEROUS_TEXT_PREFIXES = [
  '<svg',
  '<?xml',
  '<!doctype',
  '<html',
  '<script',
  '<iframe',
  '<body',
];

function readHeaderBytes(input, length = 64) {
  if (Buffer.isBuffer(input)) {
    return input.subarray(0, length);
  }
  if (typeof input === 'string' && input.trim()) {
    const fd = fs.openSync(input, 'r');
    try {
      const buf = Buffer.alloc(length);
      const bytesRead = fs.readSync(fd, buf, 0, length, 0);
      return buf.subarray(0, bytesRead);
    } finally {
      fs.closeSync(fd);
    }
  }
  return Buffer.alloc(0);
}

/**
 * Detect real file type strictly from binary magic bytes (0 external dependencies).
 * Explicitly rejects SVG/XML/HTML/JS active-content payloads even if renamed to .jpg/.png.
 * Returns { category: 'image'|'audio'|'video'|'pdf', mime, ext } or null.
 */
function detectMagicFileType(input) {
  const buf = readHeaderBytes(input, 64);
  if (!buf || buf.length < 4) return null;

  // 1. Explicitly reject active text/markup payloads (<svg>, <?xml>, <html>, <script>)
  const asciiProbe = buf.toString('utf8').replace(/^\uFEFF/, '').trimStart().toLowerCase();
  for (const dangerous of DANGEROUS_TEXT_PREFIXES) {
    if (asciiProbe.startsWith(dangerous)) {
      return null;
    }
  }

  // 2. Images
  // JPEG: FF D8 FF
  if (buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff) {
    return { category: 'image', mime: 'image/jpeg', ext: '.jpg' };
  }
  // PNG: 89 50 4E 47 0D 0A 1A 0A
  if (
    buf.length >= 8 &&
    buf[0] === 0x89 &&
    buf[1] === 0x50 &&
    buf[2] === 0x4e &&
    buf[3] === 0x47 &&
    buf[4] === 0x0d &&
    buf[5] === 0x0a &&
    buf[6] === 0x1a &&
    buf[7] === 0x0a
  ) {
    return { category: 'image', mime: 'image/png', ext: '.png' };
  }
  // GIF: GIF87a / GIF89a
  if (buf.length >= 6 && (buf.subarray(0, 6).toString('ascii') === 'GIF87a' || buf.subarray(0, 6).toString('ascii') === 'GIF89a')) {
    return { category: 'image', mime: 'image/gif', ext: '.gif' };
  }
  // RIFF container: WebP vs WAV
  if (buf.length >= 12 && buf.subarray(0, 4).toString('ascii') === 'RIFF') {
    const sub = buf.subarray(8, 12).toString('ascii');
    if (sub === 'WEBP') return { category: 'image', mime: 'image/webp', ext: '.webp' };
    if (sub === 'WAVE') return { category: 'audio', mime: 'audio/wav', ext: '.wav' };
  }

  // 3. PDF: %PDF-
  if (buf.length >= 5 && buf.subarray(0, 5).toString('ascii') === '%PDF-') {
    return { category: 'pdf', mime: 'application/pdf', ext: '.pdf' };
  }

  // 4. ISO Base Media File Format (`ftyp` at offset 4): HEIC/AVIF, M4A, MP4, MOV, 3GP
  if (buf.length >= 12 && buf.subarray(4, 8).toString('ascii') === 'ftyp') {
    const brand = buf.subarray(8, 12).toString('ascii').toLowerCase();
    if (['heic', 'heix', 'hevc', 'hevx', 'mif1', 'msf1', 'avif'].includes(brand)) {
      return { category: 'image', mime: 'image/heic', ext: '.heic' };
    }
    if (['m4a ', 'm4b ', 'm4p '].includes(brand)) {
      return { category: 'audio', mime: 'audio/mp4', ext: '.m4a' };
    }
    if (brand === 'qt  ') {
      return { category: 'video', mime: 'video/quicktime', ext: '.mov' };
    }
    return { category: 'video', mime: 'video/mp4', ext: '.mp4' };
  }

  // 5. EBML container (WebM / MKV): 1A 45 DF A3
  if (buf[0] === 0x1a && buf[1] === 0x45 && buf[2] === 0xdf && buf[3] === 0xa3) {
    return { category: 'video', mime: 'video/webm', ext: '.webm' };
  }

  // 6. Audio formats
  // OGG: OggS
  if (buf.subarray(0, 4).toString('ascii') === 'OggS') {
    return { category: 'audio', mime: 'audio/ogg', ext: '.ogg' };
  }
  // MP3: ID3 tag or MPEG sync frame
  if (
    buf.subarray(0, 3).toString('ascii') === 'ID3' ||
    (buf[0] === 0xff && (buf[1] & 0xe0) === 0xe0 && (buf[1] & 0x06) !== 0)
  ) {
    return { category: 'audio', mime: 'audio/mpeg', ext: '.mp3' };
  }
  // Raw AAC ADTS: FF F1 or FF F9
  if (buf[0] === 0xff && (buf[1] === 0xf1 || buf[1] === 0xf9)) {
    return { category: 'audio', mime: 'audio/aac', ext: '.aac' };
  }

  return null;
}

function removeFileQuietly(filePath) {
  if (!filePath) return;
  try {
    if (fs.existsSync(filePath)) {
      fs.unlinkSync(filePath);
    }
  } catch (_) {}
}

/**
 * Validate an uploaded file's magic bytes against allowed categories.
 * Note: WebM/MP4 containers can carry audio-only tracks (e.g. browser/Android MediaRecorder),
 * so 'audio' category also accepts audio/video container headers when explicitly permitted.
 */
async function validateUploadedFileMagic(filePath, allowedCategories = ['image']) {
  try {
    const detected = detectMagicFileType(filePath);
    if (!detected) {
      return { ok: false, reason: 'UNRECOGNIZED_OR_FORBIDDEN_MAGIC_BYTES', detected: null };
    }
    const allowed = new Set(allowedCategories);
    const matchedDirect = allowed.has(detected.category);
    const matchedAudioContainer =
      allowed.has('audio') && (detected.mime === 'video/webm' || detected.mime === 'video/mp4');

    if (!matchedDirect && !matchedAudioContainer) {
      return {
        ok: false,
        reason: `CATEGORY_NOT_ALLOWED:${detected.category}`,
        detected,
      };
    }

    return {
      ok: true,
      mime: detected.mime,
      ext: detected.ext,
      category: detected.category,
    };
  } catch (err) {
    return { ok: false, reason: err.message || 'MAGIC_READ_ERROR', detected: null };
  }
}

module.exports = {
  detectMagicFileType,
  validateUploadedFileMagic,
  removeFileQuietly,
};
