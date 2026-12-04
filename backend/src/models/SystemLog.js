const crypto = require('crypto');
const mongoose = require('mongoose');

const GENESIS_SYSTEM_LOG_HASH = 'GENESIS_SAFESOLO_SYSTEM_AUDIT_CHAIN_V1';

// Khóa tuần tự hóa ghi chuỗi băm trong cùng tiến trình Node để tránh race condition khi nhiều log tạo song song
let chainWriteQueue = Promise.resolve();

function canonicalizeForHash(value) {
  if (value === null || value === undefined) return null;
  if (value instanceof Date) return value.toISOString();
  if (Array.isArray(value)) return value.map((item) => canonicalizeForHash(item));
  if (typeof value === 'object') {
    const sorted = {};
    for (const key of Object.keys(value).sort()) {
      if (value[key] !== undefined) {
        sorted[key] = canonicalizeForHash(value[key]);
      }
    }
    return sorted;
  }
  return value;
}

function computeSystemLogHash(doc = {}) {
  const payload = canonicalizeForHash({
    _id: String(doc._id || ''),
    chainSeq: Number(doc.chainSeq || 0),
    prevHash: String(doc.prevHash || GENESIS_SYSTEM_LOG_HASH),
    incidentId: doc.incidentId ? String(doc.incidentId) : null,
    actionType: String(doc.actionType || ''),
    description: String(doc.description || ''),
    requestId: doc.requestId ? String(doc.requestId) : null,
    metadata: doc.metadata || {},
    createdAt: doc.createdAt ? new Date(doc.createdAt).toISOString() : '',
  });
  return crypto.createHash('sha256').update(JSON.stringify(payload)).digest('hex');
}

const SystemLogSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    incidentId: { type: String, default: null, index: true },
    actionType: { type: String, required: true, index: true },
    description: { type: String, default: '' },
    metadata: { type: mongoose.Schema.Types.Mixed, default: {} },
    // Nhóm 41B: Tamper-Evident SHA-256 Hash-Chained Audit Log
    requestId: { type: String, default: null },
    chainSeq: { type: Number, default: null, index: true },
    prevHash: { type: String, default: null },
    entryHash: { type: String, default: null, index: true },
  },
  {
    timestamps: { createdAt: 'createdAt', updatedAt: false },
    versionKey: false,
  },
);

SystemLogSchema.pre('save', function attachHashChain(next) {
  if (!this.isNew || this.entryHash) {
    return next();
  }

  const doc = this;
  const run = async () => {
    if (!doc.createdAt) {
      doc.createdAt = new Date();
    }
    const Model = doc.constructor;
    let latest = null;
    if (mongoose.connection.readyState === 1) {
      latest = await Model.findOne({ entryHash: { $ne: null }, chainSeq: { $ne: null } })
        .sort({ chainSeq: -1 })
        .select('chainSeq entryHash')
        .lean()
        .catch(() => null);
    }
    doc.chainSeq = Number(latest?.chainSeq || 0) + 1;
    doc.prevHash = latest?.entryHash || GENESIS_SYSTEM_LOG_HASH;
    doc.entryHash = computeSystemLogHash(doc);
  };

  chainWriteQueue = chainWriteQueue.then(run, run);
  chainWriteQueue.then(() => next()).catch((err) => next(err));
});

SystemLogSchema.statics.computeEntryHash = computeSystemLogHash;
SystemLogSchema.statics.GENESIS_HASH = GENESIS_SYSTEM_LOG_HASH;

const SystemLog = mongoose.models.SystemLog || mongoose.model('SystemLog', SystemLogSchema);

module.exports = SystemLog;
