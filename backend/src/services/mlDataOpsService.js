const MlTelemetryRecord = require('../models/MlTelemetryRecord');
const SystemLog = require('../models/SystemLog');

const VALID_MODELS = new Set([
  'ML0_VITALS',
  'ML1_FALL_5CLASS',
  'ML2_JOURNEY',
  'ML3_WELLNESS_DRIFT',
  'ML4_DISPATCH_ETA',
  'ML5_AMBUSH_FRAUD',
]);

const VALID_HITL = new Set([
  'UNVERIFIED',
  'CONFIRMED_TRUE',
  'FALSE_POSITIVE',
  'MISSED_NEGATIVE',
  'ADMIN_OVERRIDE',
]);

const PII_KEYS = new Set([
  'phone',
  'phoneNumber',
  'email',
  'nationalId',
  'cccd',
  'doorCode',
  'address',
  'exactAddress',
  'password',
  'token',
]);

// Dedupe ngắn trong bộ nhớ (10 giây cho cùng entityId + modelId) tránh spam DB khi telemetry gửi dày
const recentIngestCache = new Map();

function stripPiiFromFeatures(raw) {
  if (!raw || typeof raw !== 'object') return {};
  const clean = {};
  for (const [k, v] of Object.entries(raw)) {
    if (PII_KEYS.has(k) || k.toLowerCase().includes('password') || k.toLowerCase().includes('secret')) {
      continue;
    }
    if (v === null || v === undefined) continue;
    if (typeof v === 'number') {
      clean[k] = Number.isFinite(v) ? Number(v.toFixed(4)) : 0;
    } else if (typeof v === 'boolean') {
      clean[k] = v;
    } else if (typeof v === 'string') {
      clean[k] = v.slice(0, 120);
    }
  }
  return clean;
}

function computeDataQuality(rawFeatures = {}, explicitQuality = {}) {
  const keys = Object.keys(rawFeatures || {});
  const total = keys.length || 1;
  let validCount = 0;
  const detectedImputed = new Set(Array.isArray(explicitQuality.imputedFields) ? explicitQuality.imputedFields : []);

  for (const k of keys) {
    const val = rawFeatures[k];
    if (val === null || val === undefined || (typeof val === 'number' && !Number.isFinite(val))) {
      detectedImputed.add(k);
    } else {
      validCount += 1;
    }
  }

  const completenessPct =
    explicitQuality.completenessPct != null
      ? Math.max(0, Math.min(100, Math.round(Number(explicitQuality.completenessPct))))
      : Math.max(0, Math.min(100, Math.round((validCount / total) * 100)));

  return {
    completenessPct,
    imputedFields: Array.from(detectedImputed),
    guardsTriggered: Array.isArray(explicitQuality.guardsTriggered)
      ? explicitQuality.guardsTriggered.map(String).slice(0, 8)
      : [],
    sanitizedOk: true,
  };
}

/**
 * Thu thập, làm sạch PII và lưu bản ghi suy luận ML thực tế (Edge TFLite hoặc Backend Node ML).
 */
async function ingestMlTelemetry(payload = {}, options = {}) {
  const modelId = String(payload.modelId || '').toUpperCase();
  if (!VALID_MODELS.has(modelId)) {
    const err = new Error(`modelId không hợp lệ: ${modelId}`);
    err.statusCode = 400;
    throw err;
  }

  const entityId = String(payload.entityId || payload.userId || 'general');
  const dedupeKey = `${modelId}:${entityId}:${payload.predictedLabel || ''}`;
  const nowMs = Date.now();
  if (!options.skipDedupe) {
    const lastTs = recentIngestCache.get(dedupeKey);
    if (lastTs && nowMs - lastTs < 10_000) {
      return { deduped: true, modelId, entityId };
    }
    recentIngestCache.set(dedupeKey, nowMs);
    if (recentIngestCache.size > 500) {
      const oldest = recentIngestCache.keys().next().value;
      recentIngestCache.delete(oldest);
    }
  }

  const quality = computeDataQuality(payload.rawFeatureSummary, payload.dataQuality);
  const cleanFeatures = stripPiiFromFeatures(payload.rawFeatureSummary);

  const doc = await MlTelemetryRecord.create({
    modelId,
    modelVersion: String(payload.modelVersion || 'safesolo-ml-v37.0'),
    sourceRuntime: ['EDGE_TFLITE_C', 'EDGE_DART_MLP', 'SERVER_NODE_ML'].includes(payload.sourceRuntime)
      ? payload.sourceRuntime
      : 'SERVER_NODE_ML',
    entityType: ['INCIDENT', 'USER', 'JOURNEY', 'HERO_DISPATCH', 'KYC', 'ESCROW'].includes(
      String(payload.entityType || '').toUpperCase(),
    )
      ? String(payload.entityType).toUpperCase()
      : 'USER',
    entityId,
    userId: payload.userId ? String(payload.userId) : null,
    subjectName: String(payload.subjectName || '').slice(0, 100),
    rawFeatureSummary: cleanFeatures,
    dataQuality: quality,
    predictedLabel: String(payload.predictedLabel || 'UNKNOWN').slice(0, 80),
    predictedScore: Number.isFinite(Number(payload.predictedScore))
      ? Number(Number(payload.predictedScore).toFixed(4))
      : 0,
    xaiTopDrivers: Array.isArray(payload.xaiTopDrivers) ? payload.xaiTopDrivers.slice(0, 5) : [],
    latencyMs: Number.isFinite(Number(payload.latencyMs)) ? Number(Number(payload.latencyMs).toFixed(3)) : 0,
    actualOutcome: payload.actualOutcome || null,
  });

  return { deduped: false, record: doc.toObject ? doc.toObject() : doc };
}

/**
 * Gọi nội bộ không chặn luồng từ các service Backend (ML-3/4/5) — bỏ qua an toàn khi DB chưa kết nối (unit test).
 */
function recordBackendInferenceSafe(payload) {
  const mongoose = require('mongoose');
  if (mongoose.connection.readyState !== 1) return;
  ingestMlTelemetry(payload).catch(() => {
    // non-blocking telemetry capture
  });
}

async function listTelemetryRecords({ modelId, hitlStatus, entityType, q, limit = 50 } = {}) {
  const query = {};
  if (modelId && modelId !== 'ALL' && VALID_MODELS.has(String(modelId).toUpperCase())) {
    query.modelId = String(modelId).toUpperCase();
  }
  if (hitlStatus && hitlStatus !== 'ALL' && VALID_HITL.has(String(hitlStatus).toUpperCase())) {
    query.hitlStatus = String(hitlStatus).toUpperCase();
  }
  if (entityType && entityType !== 'ALL') {
    query.entityType = String(entityType).toUpperCase();
  }
  if (q && String(q).trim()) {
    const regex = new RegExp(String(q).trim().replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'i');
    query.$or = [
      { entityId: regex },
      { subjectName: regex },
      { predictedLabel: regex },
      { hitlNote: regex },
    ];
  }

  const safeLimit = Math.min(200, Math.max(1, Number(limit) || 50));
  const records = await MlTelemetryRecord.find(query)
    .sort({ createdAt: -1 })
    .limit(safeLimit)
    .lean();

  return records.map((r) => ({
    ...r,
    id: String(r._id),
  }));
}

async function labelTelemetryRecord(recordId, { hitlStatus, hitlGroundTruthLabel, hitlNote, actualOutcome }, adminUser = {}) {
  const statusUpper = String(hitlStatus || '').toUpperCase();
  if (!VALID_HITL.has(statusUpper)) {
    const err = new Error(`Nhãn HITL không hợp lệ: ${hitlStatus}`);
    err.statusCode = 400;
    throw err;
  }

  const updated = await MlTelemetryRecord.findByIdAndUpdate(
    recordId,
    {
      $set: {
        hitlStatus: statusUpper,
        hitlGroundTruthLabel: hitlGroundTruthLabel ? String(hitlGroundTruthLabel).slice(0, 80) : null,
        hitlNote: String(hitlNote || '').slice(0, 400),
        ...(actualOutcome !== undefined ? { actualOutcome } : {}),
        labeledByAdminId: adminUser.id || null,
        labeledByAdminName: adminUser.name || 'Điều phối viên TOC',
        labeledAt: new Date(),
      },
    },
    { new: true },
  ).lean();

  if (!updated) {
    const err = new Error('Không tìm thấy bản ghi suy luận ML');
    err.statusCode = 404;
    throw err;
  }

  await SystemLog.create({
    actionType: 'ML_HITL_LABEL_UPDATED',
    metadata: {
      recordId: String(recordId),
      modelId: updated.modelId,
      hitlStatus: statusUpper,
      hitlGroundTruthLabel: updated.hitlGroundTruthLabel,
      actorName: adminUser.name || 'TOC Admin',
      actorRole: adminUser.role || 'admin',
    },
  }).catch(() => {});

  return { ...updated, id: String(updated._id) };
}

/**
 * Báo cáo sức khỏe đường ống thu thập, xử lý & kiểm định dữ liệu 6 mô hình ML (Real MongoDB Aggregation).
 */
async function getDataPipelineHealth(days = 30) {
  const safeDays = Math.min(90, Math.max(1, Number(days) || 30));
  const since = new Date(Date.now() - safeDays * 24 * 60 * 60 * 1000);

  const records = await MlTelemetryRecord.find({ createdAt: { $gte: since } })
    .sort({ createdAt: -1 })
    .limit(2000)
    .lean()
    .catch(() => []);

  const byModel = {};
  for (const m of VALID_MODELS) {
    byModel[m] = {
      modelId: m,
      totalRecords: 0,
      verifiedCount: 0,
      confirmedTrue: 0,
      falsePositive: 0,
      missedNegative: 0,
      adminOverride: 0,
      avgCompletenessPct: 100,
      imputedCount: 0,
      guardsTriggeredCount: 0,
      avgLatencyMs: 0,
      livePrecisionPct: null,
    };
  }

  const dailyBuckets = new Map();
  let totalCompleteness = 0;
  let totalImputed = 0;
  let totalGuardsTriggered = 0;
  let totalVerified = 0;
  let totalConfirmedTrue = 0;
  let totalFalsePositive = 0;
  const etaErrors = [];

  for (const rec of records) {
    const bucket = byModel[rec.modelId];
    if (!bucket) continue;

    bucket.totalRecords += 1;
    const comp = Number(rec.dataQuality?.completenessPct ?? 100);
    totalCompleteness += comp;
    bucket.avgCompletenessPct =
      ((bucket.avgCompletenessPct * (bucket.totalRecords - 1)) + comp) / bucket.totalRecords;

    if (Array.isArray(rec.dataQuality?.imputedFields) && rec.dataQuality.imputedFields.length > 0) {
      bucket.imputedCount += 1;
      totalImputed += 1;
    }
    if (Array.isArray(rec.dataQuality?.guardsTriggered) && rec.dataQuality.guardsTriggered.length > 0) {
      bucket.guardsTriggeredCount += 1;
      totalGuardsTriggered += 1;
    }
    const lat = Number(rec.latencyMs || 0);
    bucket.avgLatencyMs =
      ((bucket.avgLatencyMs * (bucket.totalRecords - 1)) + lat) / bucket.totalRecords;

    if (rec.hitlStatus && rec.hitlStatus !== 'UNVERIFIED') {
      bucket.verifiedCount += 1;
      totalVerified += 1;
      if (rec.hitlStatus === 'CONFIRMED_TRUE') {
        bucket.confirmedTrue += 1;
        totalConfirmedTrue += 1;
      } else if (rec.hitlStatus === 'FALSE_POSITIVE') {
        bucket.falsePositive += 1;
        totalFalsePositive += 1;
      } else if (rec.hitlStatus === 'MISSED_NEGATIVE') {
        bucket.missedNegative += 1;
      } else if (rec.hitlStatus === 'ADMIN_OVERRIDE') {
        bucket.adminOverride += 1;
      }
    }

    if (
      rec.modelId === 'ML4_DISPATCH_ETA' &&
      rec.actualOutcome &&
      Number.isFinite(Number(rec.actualOutcome.actualEtaMin))
    ) {
      etaErrors.push(Math.abs(Number(rec.actualOutcome.actualEtaMin) - Number(rec.predictedScore || 0)));
    }

    const dayKey = new Date(rec.createdAt).toISOString().slice(0, 10);
    const dRow = dailyBuckets.get(dayKey) || { date: dayKey, total: 0, verified: 0, edge: 0, server: 0 };
    dRow.total += 1;
    if (rec.hitlStatus !== 'UNVERIFIED') dRow.verified += 1;
    if (rec.sourceRuntime === 'SERVER_NODE_ML') dRow.server += 1;
    else dRow.edge += 1;
    dailyBuckets.set(dayKey, dRow);
  }

  for (const m of Object.keys(byModel)) {
    const b = byModel[m];
    b.avgCompletenessPct = Number(b.avgCompletenessPct.toFixed(1));
    b.avgLatencyMs = Number(b.avgLatencyMs.toFixed(2));
    const denom = b.confirmedTrue + b.falsePositive;
    b.livePrecisionPct = denom > 0 ? Number(((b.confirmedTrue / denom) * 100).toFixed(1)) : null;
  }

  const totalCount = records.length;
  const globalPrecisionDenom = totalConfirmedTrue + totalFalsePositive;
  const livePrecisionPct =
    globalPrecisionDenom > 0
      ? Number(((totalConfirmedTrue / globalPrecisionDenom) * 100).toFixed(1))
      : null;

  const liveEtaMaeMin =
    etaErrors.length > 0
      ? Number((etaErrors.reduce((a, b) => a + b, 0) / etaErrors.length).toFixed(2))
      : null;

  return {
    windowDays: safeDays,
    summary: {
      totalCollected: totalCount,
      avgCompletenessPct: totalCount > 0 ? Number((totalCompleteness / totalCount).toFixed(1)) : 100,
      imputedRecordsCount: totalImputed,
      safetyGuardsTriggeredCount: totalGuardsTriggered,
      verifiedHitlCount: totalVerified,
      unverifiedQueueCount: totalCount - totalVerified,
      livePrecisionPct,
      liveEtaMaeMin,
    },
    byModel: Object.values(byModel),
    dailyTrend: Array.from(dailyBuckets.values()).sort((a, b) => a.date.localeCompare(b.date)),
    generatedAt: new Date().toISOString(),
  };
}

/**
 * Xuất bộ dữ liệu sạch (không chứa PII) dạng JSONL hoặc CSV phục vụ tái huấn luyện mô hình Python.
 */
async function exportTrainingDataset({ modelId = 'ALL', onlyVerified = false, format = 'jsonl' } = {}) {
  const query = {};
  if (modelId && modelId !== 'ALL' && VALID_MODELS.has(String(modelId).toUpperCase())) {
    query.modelId = String(modelId).toUpperCase();
  }
  if (onlyVerified) {
    query.hitlStatus = { $ne: 'UNVERIFIED' };
  }

  const rows = await MlTelemetryRecord.find(query).sort({ createdAt: -1 }).limit(5000).lean();
  const cleanRows = rows.map((r) => ({
    recordId: String(r._id),
    timestamp: new Date(r.createdAt).toISOString(),
    modelId: r.modelId,
    modelVersion: r.modelVersion,
    sourceRuntime: r.sourceRuntime,
    features: stripPiiFromFeatures(r.rawFeatureSummary),
    completenessPct: r.dataQuality?.completenessPct ?? 100,
    predictedLabel: r.predictedLabel,
    predictedScore: r.predictedScore,
    hitlStatus: r.hitlStatus,
    groundTruthLabel: r.hitlGroundTruthLabel || (r.hitlStatus === 'CONFIRMED_TRUE' ? r.predictedLabel : null),
  }));

  if (String(format).toLowerCase() === 'csv') {
    const header = [
      'recordId',
      'timestamp',
      'modelId',
      'sourceRuntime',
      'completenessPct',
      'predictedLabel',
      'predictedScore',
      'hitlStatus',
      'groundTruthLabel',
      'featuresJson',
    ];
    const escapeCsv = (v) => `"${String(v ?? '').replace(/"/g, '""')}"`;
    const lines = [
      header.join(','),
      ...cleanRows.map((row) =>
        [
          row.recordId,
          row.timestamp,
          row.modelId,
          row.sourceRuntime,
          row.completenessPct,
          row.predictedLabel,
          row.predictedScore,
          row.hitlStatus,
          row.groundTruthLabel || '',
          JSON.stringify(row.features),
        ]
          .map(escapeCsv)
          .join(','),
      ),
    ];
    return {
      mimeType: 'text/csv; charset=utf-8',
      filename: `safesolo-ml-dataset-${String(modelId).toLowerCase()}.csv`,
      count: cleanRows.length,
      content: lines.join('\n'),
    };
  }

  return {
    mimeType: 'application/x-ndjson; charset=utf-8',
    filename: `safesolo-ml-dataset-${String(modelId).toLowerCase()}.jsonl`,
    count: cleanRows.length,
    content: cleanRows.map((row) => JSON.stringify(row)).join('\n'),
  };
}

module.exports = {
  stripPiiFromFeatures,
  computeDataQuality,
  ingestMlTelemetry,
  recordBackendInferenceSafe,
  listTelemetryRecords,
  labelTelemetryRecord,
  getDataPipelineHealth,
  exportTrainingDataset,
};
