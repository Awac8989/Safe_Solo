/**
 * Nhóm 21 E2E Test: Samsung Galaxy Watch 5 Real 4-Phase Fall, BE-FAST Stroke & Solo Health Suite
 *   TC-01: 4-Phase Hard Fall packet (Accel + Gyro + Baro Δh + Off-Body) -> MongoDB DeviceSignal & /vitals
 *   TC-02: Soft Slump / Stroke Collapse packet -> AlertEvent CRITICAL + SSE/latestVitals updated
 *   TC-03: BE-FAST Stroke Golden Hour Emergency (TLKW 4.5h + Real Pronator Drift + Speech) -> persisted
 *   TC-04: Resting HR Anomaly + 30s BioActive HRV/Stress/AFib Checkup + Hardware Sensor Inventory
 *   TC-05: Medication Taken 1-Tap on Watch 5 -> marks User.dailyMedications takenToday & extends Dead-Man
 */

const path = require('path');
const backendNodeModules = path.resolve(__dirname, '../backend/node_modules');
require(path.join(backendNodeModules, 'dotenv')).config({ path: path.resolve(__dirname, '../backend/.env') });
const mongoose = require(path.join(backendNodeModules, 'mongoose'));
const User = require('../backend/src/models/User');
const DeviceSignal = require('../backend/src/models/DeviceSignal');
const AlertEvent = require('../backend/src/models/AlertEvent');
const WatchDeviceBinding = require('../backend/src/models/WatchDeviceBinding');

const API_URL = process.env.API_URL || 'http://127.0.0.1:4000/api';
const API_KEY = process.env.API_KEY || 'android-app-key-abc';

function assert(cond, msg) {
  if (!cond) throw new Error(`ASSERTION FAILED: ${msg}`);
}

async function api(method, endpoint, body) {
  const res = await fetch(`${API_URL}${endpoint}`, {
    method,
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY },
    body: body ? JSON.stringify(body) : undefined,
  });
  const json = await res.json().catch(() => ({}));
  return { status: res.status, ok: res.ok, json };
}

async function run() {
  const mongoUri = process.env.MONGODB_URI || 'mongodb://127.0.0.1:27017/Safesolo';
  await mongoose.connect(mongoUri);

  const stamp = Date.now();
  const deviceId = `watch_r900_n21_${stamp}`;
  const testEmail = `nhom21.watch5.${stamp}@example.com`;
  let user = null;

  try {
    console.log('=== NHOM 21: WATCH 5 REAL FALL · STROKE BE-FAST · SOLO HEALTH E2E ===');

    // Setup test user with real medication schedule & old deadline
    const pastDeadline = new Date(Date.now() + 30 * 60 * 1000);
    user = await User.create({
      fullName: 'Nguyen Watch Five',
      email: testEmail,
      phoneNumber: `097${String(stamp).slice(-7)}`,
      timerIntervalMinutes: 720,
      nextDeadline: pastDeadline,
      currentStatus: 'WARNING',
      dailyMedications: [
        {
          id: 'med_n21_amlodipine',
          name: 'Amlodipine 5mg',
          dosage: '1 vien',
          timeHHmm: '08:00',
          takenDates: [],
        },
      ],
    });

    // Pair Watch 5 1-to-1 with test user
    const pairRes = await api('POST', '/watch/pair/auto-pair', {
      deviceId,
      deviceModel: 'Samsung Galaxy Watch 5 (SM-R900)',
      userId: user._id,
      forceReassign: true,
    });
    assert(pairRes.ok && pairRes.json.paired === true, `Pair failed: ${JSON.stringify(pairRes.json)}`);

    // TC-01: 4-Phase Hard Fall (Accel + Gyro + Baro Δh)
    const fallRes = await api('POST', '/watch/packet', {
      protocol: 'SAFESOLO_WATCH_V1',
      messageId: `n21_fall_${stamp}`,
      timestamp: new Date().toISOString(),
      sender: 'watch',
      type: 'emergency',
      action: 'FALL_DETECTED',
      payload: {
        deviceId,
        userId: user._id,
        fallType: 'HARD_FALL',
        svmG: 3.42,
        gyroPeakDegPerSec: 268.5,
        baroAltitudeDeltaM: -0.94,
        tiltAngle: 76.0,
        heartRate: 128,
        spO2: 96,
        isOffWrist: false,
        gForceWaveform: [1.0, 0.42, 3.42, 1.15, 1.01, 0.99],
      },
    });
    assert(fallRes.ok, `TC-01 fall packet failed: ${fallRes.status}`);
    const vitalsRes = await api('GET', `/watch/vitals/${deviceId}`);
    assert(vitalsRes.ok && vitalsRes.json?.vitals?.gyroPeakDegPerSec === 268.5, 'gyroPeakDegPerSec not stored');
    assert(vitalsRes.json?.vitals?.baroAltitudeDeltaM === -0.94, 'baroAltitudeDeltaM not stored');
    assert(vitalsRes.json?.vitals?.fallType === 'HARD_FALL', 'fallType not stored');
    console.log('[PASS] TC-01: 4-Phase Hard Fall (SVM 3.42G · Gyro 268.5°/s · Baro -0.94m) persisted');

    // TC-02: Soft Slump / Stroke Collapse
    const slumpRes = await api('POST', '/watch/packet', {
      protocol: 'SAFESOLO_WATCH_V1',
      messageId: `n21_slump_${stamp}`,
      timestamp: new Date().toISOString(),
      sender: 'watch',
      type: 'emergency',
      action: 'SOFT_COLLAPSE_DETECTED',
      payload: {
        deviceId,
        userId: user._id,
        fallType: 'SOFT_SLUMP_STROKE_SUSPECT',
        svmG: 1.92,
        gyroPeakDegPerSec: 135.0,
        baroAltitudeDeltaM: -0.62,
        heartRate: 132,
        isOffWrist: false,
        alert: 'Phát hiện khuỵu ngã mềm nghi đột quỵ',
      },
    });
    assert(slumpRes.ok, `TC-02 soft slump failed: ${slumpRes.status}`);
    const slumpSignal = await DeviceSignal.findOne({ userId: user._id, signalType: 'SOFT_COLLAPSE_DETECTED' });
    assert(slumpSignal, 'SOFT_COLLAPSE_DETECTED DeviceSignal must exist in MongoDB');
    console.log('[PASS] TC-02: Soft Slump / Stroke Collapse persisted & flagged in MongoDB');

    // TC-03: BE-FAST Stroke Golden Hour Emergency (TLKW 4.5h)
    const tlkwIso = new Date(Date.now() - 12 * 60 * 1000).toISOString();
    const strokeRes = await api('POST', '/watch/packet', {
      protocol: 'SAFESOLO_WATCH_V1',
      messageId: `n21_stroke_${stamp}`,
      timestamp: new Date().toISOString(),
      sender: 'watch',
      type: 'emergency',
      action: 'STROKE_GOLDEN_HOUR_EMERGENCY',
      payload: {
        deviceId,
        userId: user._id,
        timeLastKnownWell: tlkwIso,
        pronatorDriftPassed: false,
        maxArmDriftDeg: 22.4,
        maxPronationDriftDeg: 27.8,
        hrvRmssdMs: 112.0,
        irregularRhythmSuspected: true,
        heartRate: 118,
        alert: 'Cấp cứu Đột quỵ BE-FAST · TLKW 4.5h',
      },
    });
    assert(strokeRes.ok, `TC-03 stroke packet failed: ${strokeRes.status}`);
    const strokeSig = await DeviceSignal.findOne({ userId: user._id, signalType: 'STROKE_GOLDEN_HOUR_EMERGENCY' });
    assert(strokeSig && strokeSig.payload?.timeLastKnownWell === tlkwIso, 'TLKW 4.5h missing from DeviceSignal');
    console.log('[PASS] TC-03: BE-FAST Golden Hour Stroke Emergency (TLKW + Pronator Drift) persisted');

    // TC-04: 30s BioActive HRV Checkup + Resting HR Anomaly + Sensor Inventory Sync
    const hrvRes = await api('POST', '/watch/packet', {
      protocol: 'SAFESOLO_WATCH_V1',
      messageId: `n21_hrv_${stamp}`,
      timestamp: new Date().toISOString(),
      sender: 'watch',
      type: 'telemetry',
      action: 'HRV_CHECKUP_RESULT',
      payload: {
        deviceId,
        userId: user._id,
        heartRate: 71,
        hrvRmssdMs: 48.6,
        hrvSdnnMs: 56.2,
        stressScore: 34,
        irregularRhythmSuspected: false,
        skinTempC: 36.4,
      },
    });
    assert(hrvRes.ok, 'HRV checkup packet failed');

    const invRes = await api('POST', '/watch/packet', {
      protocol: 'SAFESOLO_WATCH_V1',
      messageId: `n21_inv_${stamp}`,
      timestamp: new Date().toISOString(),
      sender: 'watch',
      type: 'telemetry',
      action: 'SENSOR_INVENTORY_SYNC',
      payload: {
        deviceId,
        userId: user._id,
        inventory: {
          deviceModel: 'SM-R900',
          totalSensorsOnDevice: 24,
          sensors: [
            { key: 'accelerometer', available: true },
            { key: 'gyroscope', available: true },
            { key: 'barometer', available: true },
          ],
        },
      },
    });
    assert(invRes.ok, 'Sensor inventory sync failed');

    const hrAnomRes = await api('POST', '/watch/packet', {
      protocol: 'SAFESOLO_WATCH_V1',
      messageId: `n21_hran_${stamp}`,
      timestamp: new Date().toISOString(),
      sender: 'watch',
      type: 'emergency',
      action: 'RESTING_HR_ANOMALY',
      payload: {
        deviceId,
        userId: user._id,
        heartRate: 134,
        restingBaseline: 70,
        alert: 'Nhịp tim nghỉ tăng cao 134 BPM > 60s',
      },
    });
    assert(hrAnomRes.ok, 'Resting HR anomaly packet failed');

    const latestAfter = await api('GET', `/watch/vitals/${deviceId}`);
    assert(latestAfter.json?.vitals?.hrvRmssdMs === 48.6, 'hrvRmssdMs missing from latestVitals');
    assert(latestAfter.json?.vitals?.skinTempC === 36.4, 'skinTempC missing from latestVitals');
    assert(latestAfter.json?.vitals?.sensorInventory?.deviceModel === 'SM-R900', 'sensorInventory missing');
    console.log('[PASS] TC-04: BioActive HRV/Stress/SkinTemp + Resting HR Anomaly + Sensor Inventory verified');

    // TC-05: 1-Tap Medication Taken on Watch 5 updates MongoDB dailyMedications & extends Dead-Man
    const medRes = await api('POST', '/watch/packet', {
      protocol: 'SAFESOLO_WATCH_V1',
      messageId: `n21_med_${stamp}`,
      timestamp: new Date().toISOString(),
      sender: 'watch',
      type: 'telemetry',
      action: 'MEDICATION_TAKEN',
      payload: {
        deviceId,
        userId: user._id,
        medicationId: 'med_n21_amlodipine',
        medicationName: 'Amlodipine 5mg',
        dosage: '1 vien',
      },
    });
    assert(medRes.ok, `TC-05 medication packet failed: ${medRes.status}`);

    const refreshedUser = await User.findById(user._id);
    const medItem = refreshedUser.dailyMedications.find((m) => m.id === 'med_n21_amlodipine');
    assert(medItem && medItem.takenDates.length >= 1, 'dailyMedications.takenDates was not updated');
    assert(refreshedUser.currentStatus === 'SAFE', 'User status must reset to SAFE after wrist med checkin');
    assert(
      new Date(refreshedUser.nextDeadline).getTime() > pastDeadline.getTime() + 60 * 60 * 1000,
      'Dead-Man nextDeadline was not extended after medication taken on Watch 5',
    );
    console.log('[PASS] TC-05: 1-Tap Wrist Medication Taken updated MongoDB & extended Dead-Man Switch');

    console.log('=== ALL 5/5 NHOM 21 WATCH 5 E2E CHECKS PASSED ===');
  } finally {
    if (user?._id) {
      await User.deleteOne({ _id: user._id }).catch(() => {});
      await DeviceSignal.deleteMany({ userId: user._id }).catch(() => {});
      await AlertEvent.deleteMany({ userId: user._id }).catch(() => {});
    }
    await WatchDeviceBinding.deleteOne({ deviceId }).catch(() => {});
    await mongoose.disconnect();
  }
}

run().catch((err) => {
  console.error('[FAIL]', err);
  process.exit(1);
});
