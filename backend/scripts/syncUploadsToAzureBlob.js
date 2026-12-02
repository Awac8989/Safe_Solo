#!/usr/bin/env node
/**
 * SafeSolo Uploads -> Azure Blob Storage Migration Script
 *
 * Upload toan bo anh/am thanh hien co trong backend/uploads len Azure Blob Storage,
 * va tuy chon cap nhat URL cu (/uploads/...) trong MongoDB thanh URL Azure Blob.
 *
 * Cach chay:
 *   AZURE_STORAGE_CONNECTION_STRING="..." node scripts/syncUploadsToAzureBlob.js
 *   AZURE_STORAGE_CONNECTION_STRING="..." MONGODB_URI="..." node scripts/syncUploadsToAzureBlob.js --update-db
 */

require('dotenv').config();
const fs = require('fs');
const path = require('path');
const mongoose = require('mongoose');
const storageService = require('../src/services/storageService');

const UPLOADS_ROOT = path.join(__dirname, '..', 'uploads');

function walkFiles(dirPath, rootPath = dirPath) {
  const results = [];
  if (!fs.existsSync(dirPath)) return results;

  for (const entry of fs.readdirSync(dirPath, { withFileTypes: true })) {
    const fullPath = path.join(dirPath, entry.name);
    if (entry.isDirectory()) {
      results.push(...walkFiles(fullPath, rootPath));
    } else if (entry.isFile() && entry.name !== '.gitkeep') {
      const relPath = path.relative(rootPath, fullPath).replace(/\\/g, '/');
      results.push({ fullPath, relPath });
    }
  }
  return results;
}

async function rewriteRelativeUploadUrls(urlMap) {
  const mongoUri = process.env.MONGODB_URI;
  if (!mongoUri) {
    console.warn('[Canh bao] Khong co MONGODB_URI, bo qua buoc cap nhat DB.');
    return;
  }

  await mongoose.connect(mongoUri, {
    dbName: process.env.MONGODB_DB_NAME || 'Safesolo',
  });

  try {
    const db = mongoose.connection.db;
    const targets = [
      { col: 'kycdocuments', fields: ['frontImageUrl', 'backImageUrl', 'certificateImageUrl'] },
      { col: 'hazardreports', fields: ['timemarkPhotoUrl', 'imageUrl'] },
      { col: 'safemoments', fields: ['photoUrl'] },
      { col: 'messages', fields: ['content'] },
    ];

    let updatedDocs = 0;
    for (const target of targets) {
      const collection = db.collection(target.col);
      for (const [relUrl, publicUrl] of urlMap.entries()) {
        for (const field of target.fields) {
          const res = await collection.updateMany(
            { [field]: relUrl },
            { $set: { [field]: publicUrl } },
          );
          updatedDocs += res.modifiedCount || 0;
        }
      }
    }
    console.log(`[OK] Da cap nhat ${updatedDocs} truong URL trong MongoDB sang Azure Blob.`);
  } finally {
    await mongoose.disconnect();
  }
}

async function main() {
  const updateDb = process.argv.includes('--update-db');

  if (!storageService.isAzureBlobEnabled()) {
    console.error('[LOI] Thieu AZURE_STORAGE_CONNECTION_STRING hoac AZURE_STORAGE_ACCOUNT_NAME/KEY.');
    process.exit(1);
  }

  const files = walkFiles(UPLOADS_ROOT);
  console.log(`[Azure Blob Sync] Tim thay ${files.length} file trong ${UPLOADS_ROOT}`);

  const urlMap = new Map();
  for (const item of files) {
    const publicUrl = await storageService.uploadLocalFileToBlob(item.fullPath, item.relPath);
    const legacyUrl = `/uploads/${item.relPath}`;
    urlMap.set(legacyUrl, publicUrl);
    console.log(`  -> ${legacyUrl} => ${publicUrl}`);
  }

  if (updateDb && urlMap.size > 0) {
    await rewriteRelativeUploadUrls(urlMap);
  }

  console.log('[OK] Hoan tat dong bo uploads len Azure Blob Storage!');
}

main().catch((err) => {
  console.error('[LOI]', err.message);
  process.exit(1);
});
