const fs = require('fs');
const path = require('path');
const {
  BlobServiceClient,
  StorageSharedKeyCredential,
} = require('@azure/storage-blob');
const { isPrivateUploadPath, signMediaPath } = require('../lib/mediaUrlSigner');

const MIME_BY_EXT = {
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.png': 'image/png',
  '.webp': 'image/webp',
  '.gif': 'image/gif',
  '.heic': 'image/heic',
  '.mp3': 'audio/mpeg',
  '.wav': 'audio/wav',
  '.m4a': 'audio/mp4',
  '.aac': 'audio/aac',
  '.ogg': 'audio/ogg',
  '.mp4': 'video/mp4',
  '.mov': 'video/quicktime',
  '.webm': 'video/webm',
  '.mkv': 'video/x-matroska',
  '.pdf': 'application/pdf',
};

let cachedClient = null;
let cachedKey = '';
let ensuredContainerKey = '';
let containerIsPrivate = false;

function getAzureConfig() {
  const connectionString = (process.env.AZURE_STORAGE_CONNECTION_STRING || '').trim();
  const accountName = (process.env.AZURE_STORAGE_ACCOUNT_NAME || '').trim();
  const accountKey = (process.env.AZURE_STORAGE_ACCOUNT_KEY || '').trim();
  const containerName = (process.env.AZURE_STORAGE_CONTAINER || 'uploads').trim() || 'uploads';
  const publicBaseUrl = (process.env.AZURE_STORAGE_PUBLIC_BASE_URL || '').trim().replace(/\/+$/, '');
  const proxyModeRaw = (process.env.AZURE_STORAGE_PROXY_UPLOADS || 'auto').trim().toLowerCase();

  const hasConnString = connectionString.length > 0;
  const hasSharedKey = accountName.length > 0 && accountKey.length > 0;

  return {
    enabled: hasConnString || hasSharedKey,
    connectionString,
    accountName,
    accountKey,
    containerName,
    publicBaseUrl,
    proxyModeRaw,
  };
}

function getBlobServiceClient(config) {
  const cacheKey = `${config.connectionString}|${config.accountName}|${config.accountKey}`;
  if (!cachedClient || cachedKey !== cacheKey) {
    if (config.connectionString) {
      cachedClient = BlobServiceClient.fromConnectionString(config.connectionString);
    } else {
      const credential = new StorageSharedKeyCredential(config.accountName, config.accountKey);
      cachedClient = new BlobServiceClient(
        `https://${config.accountName}.blob.core.windows.net`,
        credential,
      );
    }
    cachedKey = cacheKey;
  }
  return cachedClient;
}

async function getContainerClient(config) {
  const serviceClient = getBlobServiceClient(config);
  const containerClient = serviceClient.getContainerClient(config.containerName);
  const ensureKey = `${cachedKey}|${config.containerName}`;

  if (ensuredContainerKey !== ensureKey) {
    const allowPublic = String(process.env.AZURE_STORAGE_ALLOW_PUBLIC_BLOB || '').trim().toLowerCase() === 'true';
    if (allowPublic) {
      try {
        await containerClient.createIfNotExists({ access: 'blob' });
        containerIsPrivate = false;
      } catch (err) {
        const code = String(err?.code || err?.details?.errorCode || err?.message || '');
        if (
          code.includes('PublicAccessNotPermitted') ||
          code.includes('ContainerDisabled') ||
          err?.statusCode === 409 ||
          err?.statusCode === 403
        ) {
          await containerClient.createIfNotExists();
          containerIsPrivate = true;
        } else {
          throw err;
        }
      }
    } else {
      await containerClient.createIfNotExists();
      containerIsPrivate = true;
    }
    ensuredContainerKey = ensureKey;
  }

  return { containerClient, serviceClient };
}

function isAzureBlobEnabled() {
  return getAzureConfig().enabled;
}

function inferContentType(filePathOrName, fallbackMime) {
  const ext = path.extname(String(filePathOrName || '')).toLowerCase();
  if (MIME_BY_EXT[ext]) {
    return MIME_BY_EXT[ext];
  }
  const safeFallback = String(fallbackMime || '').trim().toLowerCase();
  if (
    safeFallback &&
    !safeFallback.includes('svg') &&
    !safeFallback.includes('html') &&
    !safeFallback.includes('javascript') &&
    !safeFallback.includes('xml')
  ) {
    return safeFallback;
  }
  return 'application/octet-stream';
}

function buildBlobName(subdir, filename) {
  const cleanName = path.basename(String(filename || 'file'));
  const cleanSubdir = String(subdir || '').trim().replace(/\\/g, '/').replace(/^\/+|\/+$/g, '');
  return [cleanSubdir, cleanName].filter(Boolean).join('/');
}

function resolveReturnedUrl(config, blockBlobClient, blobName) {
  const normalizedBlob = String(blobName).replace(/^\/+/, '');
  const forceProxy =
    config.proxyModeRaw === 'true' ||
    (config.proxyModeRaw === 'auto' && containerIsPrivate && !config.publicBaseUrl);

  if (forceProxy) {
    return `/uploads/${normalizedBlob}`;
  }
  if (config.publicBaseUrl) {
    return `${config.publicBaseUrl}/${normalizedBlob}`;
  }
  return blockBlobClient.url;
}

/**
 * Upload a multer file to Azure Blob Storage when configured.
 * Falls back cleanly to local `/uploads/...` when Azure Storage is not configured.
 */
async function persistUploadedFile(file, subdir = '') {
  if (!file) return null;

  const cleanSubdir = String(subdir || '').trim().replace(/\\/g, '/').replace(/^\/+|\/+$/g, '');
  const cleanFilename = path.basename(String(file.filename || file.originalname || 'upload'));
  const localUrl = cleanSubdir ? `/uploads/${cleanSubdir}/${cleanFilename}` : `/uploads/${cleanFilename}`;

  const config = getAzureConfig();
  if (!config.enabled) {
    return isPrivateUploadPath(localUrl) ? signMediaPath(localUrl) : localUrl;
  }

  const blobName = buildBlobName(cleanSubdir, cleanFilename);
  const { containerClient } = await getContainerClient(config);
  const blockBlobClient = containerClient.getBlockBlobClient(blobName);
  const blobHTTPHeaders = {
    blobContentType: inferContentType(cleanFilename, file.mimetype),
    blobCacheControl: 'public, max-age=31536000, immutable',
  };

  // Stream directly from disk when multer saved to disk (avoids loading 30MB videos into RAM)
  if (file.path && !file.buffer) {
    await blockBlobClient.uploadFile(file.path, { blobHTTPHeaders });
  } else {
    const body = file.buffer || (await fs.promises.readFile(file.path));
    await blockBlobClient.uploadData(body, { blobHTTPHeaders });
  }

  if (file.path && process.env.AZURE_STORAGE_KEEP_LOCAL !== 'true') {
    fs.promises.unlink(file.path).catch(() => { });
  }

  const returnedUrl = resolveReturnedUrl(config, blockBlobClient, blobName);
  return returnedUrl.startsWith('/uploads/') && isPrivateUploadPath(returnedUrl)
    ? signMediaPath(returnedUrl)
    : returnedUrl;
}

/**
 * Upload an arbitrary local file path directly to Azure Blob Storage (used by migration scripts).
 */
async function uploadLocalFileToBlob(localFilePath, relativeBlobName, contentType = null) {
  const config = getAzureConfig();
  if (!config.enabled) {
    throw new Error('AZURE_STORAGE_CONNECTION_STRING or AZURE_STORAGE_ACCOUNT_NAME/KEY is not configured.');
  }

  const blobName = String(relativeBlobName || path.basename(localFilePath))
    .replace(/\\/g, '/')
    .replace(/^\/+/, '');
  const { containerClient } = await getContainerClient(config);
  const blockBlobClient = containerClient.getBlockBlobClient(blobName);
  const body = await fs.promises.readFile(localFilePath);

  await blockBlobClient.uploadData(body, {
    blobHTTPHeaders: {
      blobContentType: inferContentType(localFilePath, contentType),
      blobCacheControl: 'public, max-age=31536000, immutable',
    },
  });

  return resolveReturnedUrl(config, blockBlobClient, blobName);
}

/**
 * Upload a backup archive buffer/file into a dedicated Azure Blob container (default: backups).
 */
async function uploadBackupToBlob(localFilePath, blobName, containerOverride = 'backups') {
  const config = getAzureConfig();
  if (!config.enabled) {
    throw new Error('Azure Storage is not configured.');
  }
  const serviceClient = getBlobServiceClient(config);
  const containerClient = serviceClient.getContainerClient(containerOverride);
  await containerClient.createIfNotExists();
  const blockBlobClient = containerClient.getBlockBlobClient(blobName);
  await blockBlobClient.uploadFile(localFilePath, {
    blobHTTPHeaders: {
      blobContentType: 'application/gzip',
    },
  });
  return blockBlobClient.url;
}

/**
 * Express fallback middleware for GET /uploads/*: serves from Azure Blob if missing on local disk.
 */
function createUploadProxyMiddleware() {
  return async (req, res, next) => {
    if (req.method !== 'GET' && req.method !== 'HEAD') {
      return next();
    }
    const config = getAzureConfig();
    if (!config.enabled) {
      return next();
    }

    const relPath = String(req.path || '').replace(/^\/+/, '');
    if (!relPath || relPath.includes('..')) {
      return next();
    }

    try {
      const serviceClient = getBlobServiceClient(config);
      const containerClient = serviceClient.getContainerClient(config.containerName);
      const blobClient = containerClient.getBlobClient(relPath);
      const exists = await blobClient.exists();
      if (!exists) {
        return next();
      }

      const props = await blobClient.getProperties();
      const totalSize = Number(props.contentLength || 0);
      res.setHeader('Content-Type', props.contentType || inferContentType(relPath));
      res.setHeader('Cache-Control', props.cacheControl || 'public, max-age=31536000, immutable');
      res.setHeader('Accept-Ranges', 'bytes');

      const rangeHeader = String(req.headers.range || '').trim();
      if (rangeHeader && totalSize > 0 && req.method === 'GET') {
        const match = /^bytes=(\d*)-(\d*)$/i.exec(rangeHeader);
        if (match) {
          const start = match[1] ? Number.parseInt(match[1], 10) : 0;
          const rawEnd = match[2] ? Number.parseInt(match[2], 10) : totalSize - 1;
          const end = Math.min(Number.isFinite(rawEnd) ? rawEnd : totalSize - 1, totalSize - 1);
          if (!Number.isFinite(start) || start < 0 || start > end || start >= totalSize) {
            res.setHeader('Content-Range', `bytes */${totalSize}`);
            return res.status(416).end();
          }
          const chunkSize = end - start + 1;
          res.status(206);
          res.setHeader('Content-Range', `bytes ${start}-${end}/${totalSize}`);
          res.setHeader('Content-Length', String(chunkSize));
          const partialRes = await blobClient.download(start, chunkSize);
          if (partialRes.readableStreamBody) {
            partialRes.readableStreamBody.on('error', () => {
              if (!res.headersSent) res.status(500).end();
            });
            return partialRes.readableStreamBody.pipe(res);
          }
        }
      }

      if (props.contentLength != null) {
        res.setHeader('Content-Length', String(props.contentLength));
      }
      if (req.method === 'HEAD') {
        return res.status(200).end();
      }

      const downloadRes = await blobClient.download(0);
      if (downloadRes.readableStreamBody) {
        downloadRes.readableStreamBody.on('error', () => {
          if (!res.headersSent) res.status(500).end();
        });
        return downloadRes.readableStreamBody.pipe(res);
      }
      return next();
    } catch (_err) {
      return next();
    }
  };
}

function getStorageSummary() {
  const config = getAzureConfig();
  if (!config.enabled) {
    return { mode: 'local', path: '/uploads' };
  }
  const accountMatch = config.connectionString.match(/AccountName=([^;]+)/i);
  const resolvedAccount = config.accountName || (accountMatch ? accountMatch[1] : 'azure-blob');
  return {
    mode: 'azure-blob',
    accountName: resolvedAccount,
    container: config.containerName,
    publicBaseUrl:
      config.publicBaseUrl || `https://${resolvedAccount}.blob.core.windows.net/${config.containerName}`,
  };
}

module.exports = {
  MIME_BY_EXT,
  isAzureBlobEnabled,
  getAzureConfig,
  getStorageSummary,
  persistUploadedFile,
  uploadLocalFileToBlob,
  uploadBackupToBlob,
  createUploadProxyMiddleware,
};
