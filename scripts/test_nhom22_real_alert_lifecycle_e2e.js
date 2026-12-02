/**
 * Nhóm 22 E2E Test: Kiểm chứng toàn bộ Chu trình Báo động Thực tế & Nghiệp vụ
 * (Live Backend + MongoDB + Real Socket.IO clients: Victim <-> Guardian <-> Hero)
 *
 * TC-01: Kết bạn GUARDIAN_SOS -> syncGuardianEmergencyContact sạch (không còn TypeError),
 *        lưu đúng email + userId, ensureUserById không chèn "Mẹ Lan".
 * TC-02: Nạn nhân bấm SOS -> Người bảo hộ nhận GUARDIAN_SOS_ALERT realtime + thẻ SOS_EMERGENCY_CARD
 *        trong phòng chat 1-1 + MedicalSnapshot thật (không ép O+) + không rò rỉ DEVICE_SIGNAL_UPDATE sang người lạ.
 * TC-03: Hủy báo nhầm (isFalseAlarm=true) -> User.currentStatus reset về 'SAFE', Người bảo hộ nhận
 *        GUARDIAN_SOS_CANCELLED, Hiệp sĩ nhận RADAR_INCIDENT_RESOLVED, và SOS lần 2 vẫn chạy 100%!
 * TC-04: Watch 5 gửi FALL_DETECTED & DEADMAN_CHECKIN thẳng lên /api/watch/packet -> tạo thật
 *        RescueIncident + báo Người bảo hộ + DEADMAN_CHECKIN gia hạn nextDeadline.
 * TC-05: Duress PIN (/api/emergencies/silent-sos) + SafeTag public không bị 401 x-api-key,
 *        giải mã đúng hồ sơ y tế thật (không debugOtp, không ép O+) + incident room nhận HERO_ACCEPTED & HERO_ARRIVED.
 */

const path = require('path');
const { io: socketClient } = require(path.resolve(__dirname, '../web-admin/node_modules/socket.io-client'));
const mongoose = require(path.resolve(__dirname, '../backend/node_modules/mongoose'));
require(path.resolve(__dirname, '../backend/node_modules/dotenv')).config({
  path: path.resolve(__dirname, '../backend/.env'),
});

const User = require('../backend/src/models/User');
const MedicalProfile = require('../backend/src/models/MedicalProfile');
const FriendConnection = require('../backend/src/models/FriendConnection');
const RescueIncident = require('../backend/src/models/RescueIncident');
const ChatRoom = require('../backend/src/models/ChatRoom');
const Message = require('../backend/src/models/Message');
const SafeTag = require('../backend/src/models/SafeTag');
const { decryptUserSensitivePayload } = require('../backend/src/lib/userSensitiveCodec');
const { decryptMessagePayload } = require('../backend/src/lib/sensitivePayloadCodec');
const jwt = require(path.resolve(__dirname, '../backend/node_modules/jsonwebtoken'));
const JWT_SECRET = process.env.JWT_SECRET || 'safesolo-dev-secret';
const generateToken = (userId, email) => jwt.sign({ userId, id: userId, email }, JWT_SECRET, { expiresIn: '1h' });

const BASE_URL = 'http://127.0.0.1:4000';
const API_KEY = 'android-app-key-abc';

function assert(cond, msg) {
  if (!cond) {
    throw new Error(`ASSERTION FAILED: ${msg}`);
  }
}

function connectSocket(token) {
  return new Promise((resolve, reject) => {
    const s = socketClient(BASE_URL, {
      transports: ['websocket'],
      auth: { token },
      timeout: 6000,
    });
    const timer = setTimeout(() => {
      s.disconnect();
      reject(new Error('Socket connect timeout'));
    }, 6000);
    s.on('connect', () => {
      clearTimeout(timer);
      resolve(s);
    });
    s.on('connect_error', (err) => {
      clearTimeout(timer);
      reject(err);
    });
  });
}

function waitForEvent(socket, eventName, timeoutMs = 6000, predicate = null) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      socket.off(eventName, handler);
      reject(new Error(`Timeout waiting for socket event: ${eventName}`));
    }, timeoutMs);
    const handler = (payload) => {
      if (!predicate || predicate(payload)) {
        clearTimeout(timer);
        socket.off(eventName, handler);
        resolve(payload);
      }
    };
    socket.on(eventName, handler);
  });
}

async function run() {
  const mongoUri = process.env.MONGODB_URI || process.env.DATABASE_URL || 'mongodb://127.0.0.1:27017/Safesolo';
  await mongoose.connect(mongoUri);

  const suffix = Date.now().toString().slice(-6);
  const victimId = `n22_victim_${suffix}`;
  const guardianId = `n22_guardian_${suffix}`;
  const strangerId = `n22_stranger_${suffix}`;
  const heroId = `n22_hero_${suffix}`;
  const tagCode = `STAG-N22${suffix.slice(-4)}`;

  let victimSocket;
  let guardianSocket;
  let strangerSocket;
  let heroSocket;

  try {
    // Seed clean users
    const now = new Date();
    await User.insertMany([
      {
        _id: victimId,
        fullName: 'Nguyễn Thị Nạn Nhân N22',
        phoneNumber: `0981${suffix}`,
        email: `victim.n22.${suffix}@safesolo.test`,
        safeId: `SS-V${suffix.slice(-5)}`,
        role: 'user',
        currentStatus: 'SAFE',
        timerIntervalMinutes: 720,
        lastCheckinTime: now,
        nextDeadline: new Date(now.getTime() + 720 * 60000),
        lastKnownLocation: { lat: 10.7812, lng: 106.6951, updatedAt: now },
      },
      {
        _id: guardianId,
        fullName: 'Trần Bảo Hộ N22',
        phoneNumber: `0982${suffix}`,
        email: `guardian.n22.${suffix}@safesolo.test`,
        safeId: `SS-G${suffix.slice(-5)}`,
        role: 'user',
        currentStatus: 'SAFE',
        timerIntervalMinutes: 720,
        lastCheckinTime: now,
        nextDeadline: new Date(now.getTime() + 720 * 60000),
      },
      {
        _id: strangerId,
        fullName: 'Người Lạ N22',
        phoneNumber: `0983${suffix}`,
        email: `stranger.n22.${suffix}@safesolo.test`,
        safeId: `SS-S${suffix.slice(-5)}`,
        role: 'user',
        currentStatus: 'SAFE',
        nextDeadline: new Date(now.getTime() + 720 * 60000),
      },
      {
        _id: heroId,
        fullName: 'BS. Hiệp Sĩ N22',
        phoneNumber: `0984${suffix}`,
        email: `hero.n22.${suffix}@safesolo.test`,
        safeId: `SS-H${suffix.slice(-5)}`,
        role: 'hero',
        isHero: true,
        isKycVerified: true,
        isOnlineForRescue: true,
        heroTier: 'TIER_PARAMEDIC_MEDIC',
        currentStatus: 'SAFE',
        nextDeadline: new Date(now.getTime() + 720 * 60000),
        lastKnownLocation: { lat: 10.7820, lng: 106.6955, updatedAt: now },
      },
    ]);

    const victimToken = generateToken(victimId, `victim.n22.${suffix}@safesolo.test`);
    const guardianToken = generateToken(guardianId, `guardian.n22.${suffix}@safesolo.test`);
    const strangerToken = generateToken(strangerId, `stranger.n22.${suffix}@safesolo.test`);
    const heroToken = generateToken(heroId, `hero.n22.${suffix}@safesolo.test`);

    const makeReq = async (method, url, body = null, extraHeaders = {}) => {
      const res = await fetch(url, {
        method,
        headers: {
          ...(body ? { 'Content-Type': 'application/json' } : {}),
          ...extraHeaders,
        },
        ...(body ? { body: JSON.stringify(body) } : {}),
      });
      const text = await res.text();
      let data = {};
      try { data = JSON.parse(text); } catch (_) { data = { raw: text }; }
      return { status: res.status, data };
    };

    const apiFor = (token) => {
      const headers = {
        'x-api-key': API_KEY,
        Authorization: `Bearer ${token}`,
      };
      return {
        get: (p) => makeReq('GET', `${BASE_URL}/api${p}`, null, headers),
        post: (p, b) => makeReq('POST', `${BASE_URL}/api${p}`, b || {}, headers),
        put: (p, b) => makeReq('PUT', `${BASE_URL}/api${p}`, b || {}, headers),
      };
    };

    const victimApi = apiFor(victimToken);
    const guardianApi = apiFor(guardianToken);
    const heroApi = apiFor(heroToken);

    [victimSocket, guardianSocket, strangerSocket, heroSocket] = await Promise.all([
      connectSocket(victimToken),
      connectSocket(guardianToken),
      connectSocket(strangerToken),
      connectSocket(heroToken),
    ]);

    // =========================================================================
    // TC-01: GUARDIAN_SOS friend sync + Real MedicalProfile + no fake "Mẹ Lan"
    // =========================================================================
    const medRes = await victimApi.put(`/users/${victimId}/medical-profile`, {
      fullName: 'Nguyễn Thị Nạn Nhân N22',
      birthYear: '1995',
      citizenId: '079195001234',
      permanentAddress: '123 Nguyễn Huệ, TP.HCM',
      bloodType: 'AB-',
      allergies: 'Aspirin, Hải sản',
      conditions: 'Hen suyễn nhẹ',
      medications: 'Ventolin',
    });
    assert(medRes.status === 200, `Update medical profile failed: ${medRes.status}`);
    assert(medRes.data.bloodType === 'AB-', `Expected bloodType AB-, got ${medRes.data.bloodType}`);
    assert(medRes.data.citizenId === '079195001234', 'citizenId must persist to MongoDB');

    // Add GUARDIAN_SOS friend via QR card
    const cardRes = await guardianApi.get('/friends/me-card');
    const qrPayload = cardRes.data?.data?.qrPayload || '';
    assert(cardRes.status === 200 && qrPayload.startsWith('safesolo://connect'), `Guardian me-card failed: ${JSON.stringify(cardRes.data)}`);
    const lookupRes = await victimApi.get(`/friends/lookup?q=${encodeURIComponent(qrPayload)}`);
    const qrToken = lookupRes.data?.data?.qrToken;
    assert(lookupRes.status === 200 && qrToken, `Lookup QR failed: ${JSON.stringify(lookupRes.data)}`);
    const addRes = await victimApi.post('/friends/request', {
      targetUserId: guardianId,
      relationshipType: 'GUARDIAN_SOS',
      connectedVia: 'QR_SCAN',
      qrToken,
    });
    assert(addRes.status === 200 || addRes.status === 201, `Add guardian friend failed: ${addRes.status}`);

    const updatedVictim = await User.findById(victimId).lean();
    const decrypted = decryptUserSensitivePayload(updatedVictim);
    assert(
      !decrypted.emergencyContacts.some((c) => c.name === 'Mẹ Lan' || c.phone === '0901112222'),
      'Fake Mẹ Lan contact must NEVER be injected!',
    );
    const syncedGuardian = decrypted.emergencyContacts.find((c) => c.userId === guardianId);
    assert(syncedGuardian, 'syncGuardianEmergencyContact must save guardian userId cleanly');
    assert(
      syncedGuardian.email === `guardian.n22.${suffix}@safesolo.test`,
      `syncGuardianEmergencyContact must persist guardian email, got ${syncedGuardian.email}`,
    );
    console.log('PASS TC-01: GUARDIAN_SOS sync + MedicalProfile (AB-, citizenId) + zero fake Mẹ Lan');

    // =========================================================================
    // TC-02: Victim broadcasts SOS -> Guardian receives GUARDIAN_SOS_ALERT + 1-1 Chat SOS Card
    //        + Stranger does NOT receive private DEVICE_SIGNAL_UPDATE
    // =========================================================================
    let strangerLeaked = false;
    strangerSocket.on('GUARDIAN_SOS_ALERT', () => {
      strangerLeaked = true;
    });
    strangerSocket.on('DEVICE_SIGNAL_UPDATE', () => {
      strangerLeaked = true;
    });

    const guardianAlertPromise = waitForEvent(
      guardianSocket,
      'GUARDIAN_SOS_ALERT',
      8000,
      (p) => p?.victimId === victimId,
    );
    const guardianChatPromise = waitForEvent(
      guardianSocket,
      'new_message',
      8000,
      (m) => m?.metadata?.cardType === 'SOS_EMERGENCY_CARD' && m?.metadata?.victimId === victimId,
    );

    const sosRes = await victimApi.post('/radar/broadcast', {
      incidentType: 'MEDICAL_EMERGENCY',
      lat: 10.7812,
      lng: 106.6951,
      severity: 1,
      severityLevel: 'P1_CRITICAL',
    });
    assert(sosRes.status === 200 || sosRes.status === 201, `Broadcast SOS failed: ${sosRes.status}`);
    const incident1Id = sosRes.data?.data?.incident?.id || sosRes.data?.data?.incident?._id;
    assert(incident1Id, 'Incident 1 ID missing');

    const [guardianAlert, chatCard] = await Promise.all([guardianAlertPromise, guardianChatPromise]);
    assert(guardianAlert.victimName === 'Nguyễn Thị Nạn Nhân N22', 'Guardian alert missing real victimName');
    assert(guardianAlert.medicalSnapshot?.bloodType === 'AB-', `Expected real AB-, got ${guardianAlert.medicalSnapshot?.bloodType}`);
    assert(chatCard.messageType === 'SAFETY_CARD', 'Expected SAFETY_CARD SOS message in 1-1 chat');
    assert(!strangerLeaked, 'Stranger MUST NOT receive victim GUARDIAN_SOS_ALERT!');

    // Also verify Hero accept + arrival reaches victim via socket even on incident room
    victimSocket.emit('incident:join', incident1Id);
    const heroAcceptedP = waitForEvent(victimSocket, 'HERO_ACCEPTED', 6000, (p) => p?.incidentId === incident1Id);
    const acceptRes = await heroApi.post(`/radar/${incident1Id}/accept`, {
      lat: 10.7820,
      lng: 106.6955,
    });
    assert(acceptRes.status === 200, `Hero accept failed: ${acceptRes.status}`);
    const acceptedEvt = await heroAcceptedP;
    assert(acceptedEvt.volunteer?.fullName === 'BS. Hiệp Sĩ N22', 'Victim must receive real Hero name on HERO_ACCEPTED');

    const heroArrivedP = waitForEvent(victimSocket, 'HERO_ARRIVED', 6000, (p) => p?.incidentId === incident1Id);
    const arrivedRes = await heroApi.post(`/radar/${incident1Id}/arrive`, {});
    assert(arrivedRes.status === 200, `Hero arrived failed: ${arrivedRes.status}`);
    await heroArrivedP;
    console.log('PASS TC-02: Guardian realtime GUARDIAN_SOS_ALERT + 1-1 Chat SOS Card + Hero Accept/Arrived live');

    // =========================================================================
    // TC-03: Cancel False Alarm -> resets User.currentStatus='SAFE', notifies Guardian & Hero,
    //        and allows a SECOND SOS right after (no permanent lockout!)
    // =========================================================================
    const guardianCancelP = waitForEvent(
      guardianSocket,
      'GUARDIAN_SOS_CANCELLED',
      6000,
      (p) => p?.victimId === victimId && p?.isFalseAlarm === true,
    );
    const heroResolvedP = waitForEvent(
      heroSocket,
      'RADAR_INCIDENT_RESOLVED',
      6000,
      (p) => p?.incidentId === incident1Id,
    );

    const cancelRes = await victimApi.post(`/emergencies/${incident1Id}/resolve`, {
      userId: victimId,
      isFalseAlarm: true,
      notes: 'Bấm nhầm khi thử nghiệm Nhóm 22',
    });
    assert(cancelRes.status === 200, `Cancel false alarm failed: ${cancelRes.status}`);

    const [cancelEvt] = await Promise.all([guardianCancelP, heroResolvedP]);
    assert(cancelEvt.reason === 'CANCELLED_FALSE_ALARM', `Expected CANCELLED_FALSE_ALARM, got ${cancelEvt.reason}`);

    const victimAfterCancel = await User.findById(victimId).lean();
    assert(
      victimAfterCancel.currentStatus === 'SAFE',
      `User.currentStatus must reset to SAFE after cancel, got ${victimAfterCancel.currentStatus}`,
    );

    // Trigger SOS #2 immediately -> Guardian MUST receive alert #2 (no permanent SOS lockout!)
    const guardianAlert2P = waitForEvent(
      guardianSocket,
      'GUARDIAN_SOS_ALERT',
      8000,
      (p) => p?.victimId === victimId && p?.incidentId !== incident1Id,
    );
    const sos2Res = await victimApi.post('/radar/broadcast', {
      incidentType: 'FALL_DETECTED',
      lat: 10.7812,
      lng: 106.6951,
      severity: 1,
      severityLevel: 'P1_CRITICAL',
    });
    assert(sos2Res.status === 200 || sos2Res.status === 201, 'Second SOS failed');
    const incident2Id = sos2Res.data?.data?.incident?.id || sos2Res.data?.data?.incident?._id;
    await guardianAlert2P;

    // Cleanly close incident 2 via Watch ALERT_CANCELLED
    await victimApi.post('/watch/packet', {
      protocol: 'SAFESOLO_WATCH_V1',
      sender: 'watch',
      type: 'command',
      action: 'ALERT_CANCELLED',
      payload: { deviceId: `watch_n22_${suffix}`, userId: victimId, reason: 'Watch safe cancel' },
    });
    const afterWatchCancel = await User.findById(victimId).lean();
    assert(afterWatchCancel.currentStatus === 'SAFE', 'Watch ALERT_CANCELLED must reset currentStatus to SAFE');
    console.log('PASS TC-03: False-Alarm Cancel resets SAFE + notifies Guardian/Hero + 2nd SOS works + Watch cancel works');

    // =========================================================================
    // TC-04: Watch 5 Direct Cloud FALL_DETECTED escalates to Guardian + DEADMAN_CHECKIN extends deadline
    // =========================================================================
    const watchGuardianAlertP = waitForEvent(
      guardianSocket,
      'GUARDIAN_SOS_ALERT',
      8000,
      (p) => p?.victimId === victimId && p?.incidentType === 'WATCH_FALL_4PHASE',
    );
    const watchFallRes = await victimApi.post('/watch/packet', {
      protocol: 'SAFESOLO_WATCH_V1',
      sender: 'watch',
      type: 'emergency',
      action: 'FALL_DETECTED',
      payload: {
        deviceId: `watch_n22_${suffix}`,
        userId: victimId,
        svmG: 3.4,
        gyroPeakDegPerSec: 265,
        baroAltitudeDeltaM: -0.75,
        heartRate: 128,
        lat: 10.7812,
        lng: 106.6951,
      },
    });
    assert(watchFallRes.status === 200 && watchFallRes.data.success === true, 'Watch FALL_DETECTED failed');
    const watchAlert = await watchGuardianAlertP;
    assert(watchAlert.incidentType === 'WATCH_FALL_4PHASE', 'Watch fall must escalate with WATCH_FALL_4PHASE');

    // Verify DEADMAN_CHECKIN from Watch 5 Tile resets SAFE & extends nextDeadline
    const oldDeadline = (await User.findById(victimId).lean()).nextDeadline;
    await new Promise((r) => setTimeout(r, 150));
    const watchCheckinRes = await victimApi.post('/watch/packet', {
      protocol: 'SAFESOLO_WATCH_V1',
      sender: 'watch',
      type: 'command',
      action: 'DEADMAN_CHECKIN',
      payload: { deviceId: `watch_n22_${suffix}`, userId: victimId },
    });
    assert(watchCheckinRes.status === 200, 'Watch DEADMAN_CHECKIN failed');
    const afterWatchCheckin = await User.findById(victimId).lean();
    assert(afterWatchCheckin.currentStatus === 'SAFE', 'DEADMAN_CHECKIN must set SAFE');
    assert(
      new Date(afterWatchCheckin.nextDeadline).getTime() > new Date(oldDeadline).getTime(),
      'DEADMAN_CHECKIN must extend nextDeadline',
    );
    assert(!strangerLeaked, 'Stranger MUST NOT receive Watch DEVICE_SIGNAL_UPDATE!');
    console.log('PASS TC-04: Watch 5 Direct Cloud FALL_DETECTED -> Real Guardian SOS + DEADMAN_CHECKIN + Zero Privacy Leak');

    // =========================================================================
    // TC-05: Duress Silent SOS + Public SafeTag without x-api-key (decrypted real AB- & zero debugOtp)
    // =========================================================================
    const duressAlertP = waitForEvent(
      guardianSocket,
      'GUARDIAN_SOS_ALERT',
      8000,
      (p) => p?.victimId === victimId && p?.covert === true,
    );
    const duressRes = await victimApi.post('/emergencies/silent-sos', { userId: victimId });
    assert(duressRes.status === 200 && duressRes.data.message === 'Alarm disabled', 'Silent SOS must camouflage response');
    const duressAlert = await duressAlertP;
    assert(duressAlert.covert === true, 'Guardian must receive covert=true flag on Duress PIN');

    // Issue SafeTag & query public endpoint WITHOUT x-api-key header (real QR/NFC phone camera scan!)
    const issueTagRes = await victimApi.post('/safetags/issue', {
      userId: victimId,
      tagType: 'SILICONE_WRISTBAND',
      customCode: tagCode,
    });
    assert(issueTagRes.status === 201, `Issue SafeTag failed: ${issueTagRes.status}`);

    const publicScanRes = await makeReq('GET', `${BASE_URL}/api/safetags/public/${tagCode}`);
    assert(publicScanRes.status === 200, `Public SafeTag scan without x-api-key must be 200, got ${publicScanRes.status}`);
    assert(publicScanRes.data?.data?.fullName === 'Nguyễn Thị Nạn Nhân N22', `SafeTag wrong fullName: ${publicScanRes.data?.data?.fullName}`);
    assert(publicScanRes.data?.data?.bloodType === 'AB-', `SafeTag wrong bloodType: ${publicScanRes.data?.data?.bloodType}`);
    assert(
      String(publicScanRes.data?.data?.allergiesSummary || '').includes('Aspirin'),
      `SafeTag allergies missing Aspirin: ${publicScanRes.data?.data?.allergiesSummary}`,
    );

    const otpReqRes = await victimApi.post(`/safetags/request-otp/${tagCode}`);
    assert(otpReqRes.status === 200, `SafeTag OTP request failed: ${otpReqRes.status}`);
    assert(otpReqRes.data?.data?.debugOtp === undefined, 'SafeTag OTP must NEVER leak debugOtp in response!');

    console.log('PASS TC-05: Duress Silent SOS (covert=true) + Public SafeTag decrypted real data (no 401, no debugOtp)');
    console.log('\nALL_NHOM22_E2E_PASS (5/5)');
  } finally {
    if (victimSocket) victimSocket.disconnect();
    if (guardianSocket) guardianSocket.disconnect();
    if (strangerSocket) strangerSocket.disconnect();
    if (heroSocket) heroSocket.disconnect();

    await Promise.allSettled([
      User.deleteMany({ _id: { $in: [victimId, guardianId, strangerId, heroId] } }),
      MedicalProfile.deleteMany({ userId: { $in: [victimId, guardianId] } }),
      FriendConnection.deleteMany({ $or: [{ requesterId: victimId }, { recipientId: victimId }] }),
      RescueIncident.deleteMany({ victimId }),
      ChatRoom.deleteMany({ participantIds: victimId }),
      Message.deleteMany({ senderId: { $in: [victimId, guardianId] } }),
      SafeTag.deleteMany({ tagCode }),
    ]);
    await mongoose.disconnect();
  }
}

run().catch((err) => {
  console.error('NHOM22_E2E_FAIL:', err);
  process.exit(1);
});
