#!/usr/bin/env node
/**
 * SafeSolo MongoDB Migration Tool (Pure Node.js + BSON EJSON, khong can mongodump/mongorestore)
 *
 * Ho tro 3 che do:
 *   1. Direct copy (tu MongoDB local -> MongoDB Atlas / Azure VM MongoDB):
 *      node scripts/migrateMongoToCloud.js --direct --source mongodb://127.0.0.1:27017/Safesolo --target "mongodb+srv://..."
 *
 *   2. Export ra thu muc EJSON:
 *      node scripts/migrateMongoToCloud.js --export --source mongodb://127.0.0.1:27017/Safesolo --out ./migration-dump
 *
 *   3. Import tu thu muc EJSON len Azure / Atlas:
 *      node scripts/migrateMongoToCloud.js --import --in ./migration-dump --target "mongodb+srv://..." --drop
 */

require('dotenv').config();
const fs = require('fs');
const path = require('path');
const mongoose = require('mongoose');

const { EJSON } = mongoose.mongo.BSON;

function parseArgs(argv) {
  const args = {
    mode: null,
    source: process.env.SOURCE_MONGODB_URI || process.env.MONGODB_URI || 'mongodb://127.0.0.1:27017/Safesolo',
    target: process.env.TARGET_MONGODB_URI || '',
    dbName: process.env.MONGODB_DB_NAME || 'Safesolo',
    outDir: path.join(__dirname, '../migration-dump'),
    inDir: path.join(__dirname, '../migration-dump'),
    drop: false,
    batchSize: 500,
  };

  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === '--direct') args.mode = 'direct';
    else if (arg === '--export') args.mode = 'export';
    else if (arg === '--import') args.mode = 'import';
    else if (arg === '--drop') args.drop = true;
    else if (arg === '--source' && argv[i + 1]) args.source = argv[++i];
    else if (arg === '--target' && argv[i + 1]) args.target = argv[++i];
    else if (arg === '--db' && argv[i + 1]) args.dbName = argv[++i];
    else if (arg === '--out' && argv[i + 1]) args.outDir = path.resolve(argv[++i]);
    else if (arg === '--in' && argv[i + 1]) args.inDir = path.resolve(argv[++i]);
    else if (arg === '--batch' && argv[i + 1]) args.batchSize = Math.max(50, Number(argv[++i]) || 500);
    else if (arg === '--help' || arg === '-h') args.mode = 'help';
  }
  return args;
}

function printHelp() {
  console.log(`
SafeSolo MongoDB Migration Tool (EJSON)
---------------------------------------
Su dung:
  node scripts/migrateMongoToCloud.js --direct --source <URI_CU> --target <URI_MOI> [--drop]
  node scripts/migrateMongoToCloud.js --export --source <URI_CU> --out ./migration-dump
  node scripts/migrateMongoToCloud.js --import --in ./migration-dump --target <URI_MOI> [--drop]

Luu y quan trong:
  Khi chuyen du lieu tu may local len Azure, hay COPY NGUYEN cac bien ma hoa tu backend/.env:
  - JWT_SECRET
  - DATA_ENCRYPTION_KEY_ID
  - DATA_ENCRYPTION_KEY
  - DATA_ENCRYPTION_KEYS
`);
}

async function openConn(uri, dbName) {
  const conn = mongoose.createConnection(uri, { dbName });
  await conn.asPromise();
  return conn;
}

async function getCollectionNames(db) {
  const cols = await db.listCollections({}, { nameOnly: true }).toArray();
  return cols.map((c) => c.name).filter((name) => !name.startsWith('system.'));
}

async function recreateIndexes(targetCollection, indexes) {
  for (const idx of indexes || []) {
    if (!idx || idx.name === '_id_') continue;
    const { key, v, ns, ...options } = idx;
    try {
      await targetCollection.createIndex(key, options);
    } catch (err) {
      console.warn(`  [Canh bao index ${idx.name}]: ${err.message}`);
    }
  }
}

async function exportDatabase(args) {
  console.log(`[Export] Ket noi nguon: ${args.source} (db=${args.dbName})`);
  const srcConn = await openConn(args.source, args.dbName);
  try {
    fs.mkdirSync(args.outDir, { recursive: true });
    const collections = await getCollectionNames(srcConn.db);
    const manifest = { exportedAt: new Date().toISOString(), dbName: args.dbName, collections: {} };

    for (const colName of collections) {
      const col = srcConn.db.collection(colName);
      const docs = await col.find({}).toArray();
      const indexes = await col.indexes().catch(() => []);
      const filePath = path.join(args.outDir, `${colName}.ejson`);
      const serialized = docs.map((d) => EJSON.stringify(d, { relaxed: false })).join('\n');
      fs.writeFileSync(filePath, serialized, 'utf8');
      manifest.collections[colName] = { count: docs.length, indexes };
      console.log(`  -> ${colName}: ${docs.length} documents`);
    }

    fs.writeFileSync(
      path.join(args.outDir, '_manifest.json'),
      EJSON.stringify(manifest, null, 2),
      'utf8',
    );
    console.log(`[OK] Da export ${collections.length} collections vao: ${args.outDir}`);
  } finally {
    await srcConn.close();
  }
}

async function importDatabase(args) {
  if (!args.target) {
    throw new Error('Thieu --target <MONGODB_URI_MOI>');
  }
  const manifestPath = path.join(args.inDir, '_manifest.json');
  if (!fs.existsSync(manifestPath)) {
    throw new Error(`Khong tim thay _manifest.json trong ${args.inDir}`);
  }

  const manifest = EJSON.parse(fs.readFileSync(manifestPath, 'utf8'));
  console.log(`[Import] Ket noi dich: ${args.target} (db=${args.dbName})`);
  const dstConn = await openConn(args.target, args.dbName);

  try {
    for (const [colName, meta] of Object.entries(manifest.collections || {})) {
      const filePath = path.join(args.inDir, `${colName}.ejson`);
      if (!fs.existsSync(filePath)) continue;

      const targetCol = dstConn.db.collection(colName);
      if (args.drop) {
        await targetCol.deleteMany({});
      }

      const raw = fs.readFileSync(filePath, 'utf8');
      const lines = raw.split('\n').filter((line) => line.trim().length > 0);
      const docs = lines.map((line) => EJSON.parse(line));

      let inserted = 0;
      for (let i = 0; i < docs.length; i += args.batchSize) {
        const batch = docs.slice(i, i + args.batchSize);
        if (batch.length === 0) continue;
        try {
          const res = await targetCol.insertMany(batch, { ordered: false });
          inserted += res.insertedCount || batch.length;
        } catch (err) {
          if (err?.result?.insertedCount) {
            inserted += err.result.insertedCount;
          }
        }
      }

      await recreateIndexes(targetCol, meta.indexes);
      console.log(`  -> ${colName}: ${inserted}/${docs.length} documents`);
    }
    console.log('[OK] Hoan tat import du lieu len Azure / Cloud MongoDB!');
  } finally {
    await dstConn.close();
  }
}

async function directMigrate(args) {
  if (!args.target) {
    throw new Error('Thieu --target <MONGODB_URI_MOI>');
  }
  console.log(`[Direct] Nguon: ${args.source}`);
  console.log(`[Direct] Dich:  ${args.target}`);
  const srcConn = await openConn(args.source, args.dbName);
  const dstConn = await openConn(args.target, args.dbName);

  try {
    const collections = await getCollectionNames(srcConn.db);
    for (const colName of collections) {
      const srcCol = srcConn.db.collection(colName);
      const dstCol = dstConn.db.collection(colName);
      const indexes = await srcCol.indexes().catch(() => []);

      if (args.drop) {
        await dstCol.deleteMany({});
      }

      const cursor = srcCol.find({}).batchSize(args.batchSize);
      let batch = [];
      let total = 0;
      let inserted = 0;

      for await (const doc of cursor) {
        batch.push(doc);
        total += 1;
        if (batch.length >= args.batchSize) {
          try {
            const res = await dstCol.insertMany(batch, { ordered: false });
            inserted += res.insertedCount || batch.length;
          } catch (err) {
            if (err?.result?.insertedCount) inserted += err.result.insertedCount;
          }
          batch = [];
        }
      }

      if (batch.length > 0) {
        try {
          const res = await dstCol.insertMany(batch, { ordered: false });
          inserted += res.insertedCount || batch.length;
        } catch (err) {
          if (err?.result?.insertedCount) inserted += err.result.insertedCount;
        }
      }

      await recreateIndexes(dstCol, indexes);
      console.log(`  -> ${colName}: ${inserted}/${total} documents`);
    }
    console.log('[OK] Da dong bo toan bo du lieu MongoDB sang Cloud!');
  } finally {
    await srcConn.close();
    await dstConn.close();
  }
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  if (!args.mode || args.mode === 'help') {
    printHelp();
    process.exit(args.mode === 'help' ? 0 : 1);
  }

  if (args.mode === 'export') {
    await exportDatabase(args);
  } else if (args.mode === 'import') {
    await importDatabase(args);
  } else if (args.mode === 'direct') {
    await directMigrate(args);
  }
}

main().catch((err) => {
  console.error('[LOI]', err.message);
  process.exit(1);
});
