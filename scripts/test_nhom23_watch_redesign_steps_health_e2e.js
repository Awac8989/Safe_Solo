/**
 * Nhóm 23 E2E Test: Galaxy Watch 5 Real Pairing (QR/Strict Code), Real Vitals (Zero Mock Defaults)
 * & Unified Daily Steps Persistence
 */

const path = require('path');
const backendNodeModules = path.resolve(__dirname, '../backend/node_modules');
require(path.join(backendNodeModules, 'dotenv')).config({ path: path.resolve(__dirname, '../backend/.env') });
const mongoose = require(path.join(backendNodeModules, 'mongoose'));
const User = require('../backend/src/models/User');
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
  const deviceId = `watch_r900_n23_${stamp}`;
  const unusedDeviceId = `watch_r900_unused_${stamp}`;
  const testEmail = `nhom23.watch.${stamp}@example.com`;
  let user = null;

  try {
    console.log('=== NHOM 23: WATCH 5 STRICT PAIRING, ZERO FAKE VITALS & DAILY STEPS E2E ===');

    user = await User.create({
      fullName: 'Nhom23 Watch User',
      email: testEmail,
      phoneNumber: `098${String(stamp).slice(-7)}`,
      timerIntervalMinutes: 720,
      nextDeadline: new Date(Date.now() + 6 * 3600 * 1000),
      currentStatus: 'SAFE',
    });

    // TC-01: Unified Daily Steps GET & PUT persistence
    const initialSteps = await api('GET', `/users/${user._id}/daily-steps`);
    assert(initialSteps.ok, `GET daily-steps failed: ${JSON.stringify(initialSteps.json)}`);
    assert(initialSteps.json.data.dailyStepGoal === 6000, `Expected default goal 6000, got ${initialSteps.json.data.dailyStepGoal}`);

    const todayKey = new Date().toISOString().slice(0, 10);
    const putSteps = await api('PUT', `/users/${user._id}/daily-steps`, {
      dayKey: todayKey,
      steps: 3420,
      dailyStepGoal: 8000,
      source: 'WATCH5',
      distanceKm: 2.34,
      calories: 117,
      hourlyBuckets: Array.from({ length: 24 }, (_, i) => (i === 8 ? 1200 : 0)),
    });
    assert(putSteps.ok, `PUT daily-steps failed: ${JSON.stringify(putSteps.json)}`);
    assert(putSteps.json.data.dailyStepGoal === 8000, 'Goal should update to 8000');

    const afterSteps = await api('GET', `/users/${user._id}/daily-steps`);
    assert(afterSteps.ok && afterSteps.json.data.dailyStepGoal === 8000, 'Persisted goal mismatch');
    const savedToday = (afterSteps.json.data.history || []).find((h) => h.dayKey === todayKey);
    assert(savedToday && savedToday.steps === 3420, 'Saved daily step record mismatch');
    console.log('✓ TC-01 Daily Steps persistence & goal update passed');

    // TC-02: Request pairing code + qrPayload & strict verification
    const reqCode = await api('POST', '/watch/pair/request-code', {
      deviceId,
      deviceModel: 'Samsung Galaxy Watch 5 (SM-R900)',
    });
    assert(reqCode.ok && reqCode.json.code && reqCode.json.qrPayload, `Missing code/qrPayload: ${JSON.stringify(reqCode.json)}`);
    assert(reqCode.json.qrPayload.includes('safesolo://watch-pair'), `Invalid qrPayload: ${reqCode.json.qrPayload}`);

    const badVerify = await api('POST', '/watch/pair/verify-code', {
      code: '000000',
      userId: String(user._id),
    });
    assert(!badVerify.ok && (badVerify.status === 400 || badVerify.status === 404), `Unknown code must be rejected, got ${badVerify.status}`);

    const goodVerify = await api('POST', '/watch/pair/verify-code', {
      code: reqCode.json.code,
      userId: String(user._id),
    });
    assert(goodVerify.ok && goodVerify.json.paired === true && goodVerify.json.deviceId === deviceId, `Valid code verify failed: ${JSON.stringify(goodVerify.json)}`);
    console.log('✓ TC-02 Strict QR/6-digit pairing verification passed');

    // TC-03: Fresh vitals have zero fake 72/98/84/4280 & accurate isOnline
    const freshVitals = await api('GET', `/watch/vitals/${unusedDeviceId}`);
    assert(freshVitals.ok, `GET vitals failed: ${freshVitals.status}`);
    assert(freshVitals.json.vitals === null && freshVitals.json.isOnline === false, `Fresh unpaired device must return vitals=null & isOnline=false: ${JSON.stringify(freshVitals.json)}`);

    const postReal = await api('POST', '/watch/vitals', {
      deviceId,
      userId: String(user._id),
      heartRate: 68,
      spO2: 97,
      steps: 3420,
      battery: 79,
      isOffWrist: false,
    });
    assert(postReal.ok, 'POST watch vitals failed');

    const afterVitals = await api('GET', `/watch/vitals/${deviceId}`);
    assert(afterVitals.ok && afterVitals.json.vitals && afterVitals.json.vitals.heartRate === 68 && afterVitals.json.vitals.isOnline === true, 'Real vitals not reflected as online');
    assert(Array.isArray(afterVitals.json.vitals.ppgWaveform) && afterVitals.json.vitals.ppgWaveform.length <= 1, 'Unexpected synthetic ppgWaveform');
    console.log('✓ TC-03 Real vitals preservation & accurate isOnline status passed');

    // TC-04: Empty medical profile (no hardcoded Đoàn Minh Quân / Mẹ Lan)
    const medRes = await api('GET', `/watch/medical-profile/${unusedDeviceId}`);
    assert(medRes.ok && medRes.json.medical, 'GET medical-profile failed');
    const med = medRes.json.medical;
    assert(med.fullName === '' && med.emergencyContactPhone === '' && med.bloodType === '', `Medical profile leaked hardcoded defaults: ${JSON.stringify(med)}`);
    console.log('✓ TC-04 Clean empty medical profile defaults passed');

    console.log('=== NHOM 23 E2E PASSED 4/4 ===');
  } finally {
    if (user) {
      await User.deleteOne({ _id: user._id }).catch(() => {});
    }
    await WatchDeviceBinding.deleteMany({ deviceId: { $in: [deviceId, unusedDeviceId] } }).catch(() => {});
    await mongoose.disconnect();
  }
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
