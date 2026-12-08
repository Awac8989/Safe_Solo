/* eslint-disable no-console */
const assert = require('assert');
const bcrypt = require('bcryptjs');

const User = require('../src/models/User');
const RescueIncident = require('../src/models/RescueIncident');
const VolunteerResponse = require('../src/models/VolunteerResponse');
const EmergencyLog = require('../src/models/EmergencyLog');
const ChatRoom = require('../src/models/ChatRoom');
const Message = require('../src/models/Message');
const FriendConnection = require('../src/models/FriendConnection');
const GuardianRelationship = require('../src/models/GuardianRelationship');
const MedicalProfile = require('../src/models/MedicalProfile');
const AlertEvent = require('../src/models/AlertEvent');
const SystemLog = require('../src/models/SystemLog');

const radarService = require('../src/services/radarService');
const sosService = require('../src/services/sosService');
const checkinPolicyService = require('../src/services/checkinPolicyService');
const chatService = require('../src/services/chatService');
const friendService = require('../src/services/friendService');
const guardianResolverService = require('../src/services/guardianResolverService');
const fcmService = require('../src/services/fcmService');
const watchRoutes = require('../src/routes/watchRoutes');
const { encryptMessagePayload } = require('../src/lib/sensitivePayloadCodec');
const {
  buildEncryptedUserSensitiveUpdate,
  decryptUserSensitivePayload,
} = require('../src/lib/userSensitiveCodec');

function chainableLean(result) {
  let current = result;
  return {
    lean: async () => current,
    select() { return this; },
    sort() { return this; },
    limit(n) {
      if (Array.isArray(current) && Number.isFinite(n)) {
        current = current.slice(0, n);
      }
      return this;
    },
    then(resolve, reject) {
      return Promise.resolve(current).then(resolve, reject);
    },
  };
}

function makeFakeIo() {
  const emissions = [];
  function makeEmitter(targets) {
    return {
      to(room) {
        return makeEmitter([...targets, room]);
      },
      emit(event, payload) {
        emissions.push({ targets: [...targets], event, payload });
      },
    };
  }
  return {
    emissions,
    sockets: { adapter: { rooms: new Map() } },
    to(room) {
      return makeEmitter([room]);
    },
    emit(event, payload) {
      emissions.push({ targets: ['*'], event, payload });
    },
  };
}

function makeMockUserDoc(overrides = {}) {
  const doc = {
    _id: overrides._id || 'u_test',
    fullName: overrides.fullName || 'Test User',
    phoneNumber: overrides.phoneNumber || '0901234567',
    email: overrides.email || 'test@safesolo.vn',
    currentStatus: 'SAFE',
    checkinStage: 'SAFE',
    checkinMode: 'INTERVAL',
    timerIntervalMinutes: 720,
    quietHoursStart: '23:00',
    quietHoursEnd: '06:00',
    emergencyContacts: [],
    emergencyContactPhones: [],
    blockedHeroIds: [],
    pushTokens: [],
    lastKnownLocation: { lat: 10.77, lng: 106.7, updatedAt: new Date() },
    ...overrides,
    async save() {
      this._savedCount = (this._savedCount || 0) + 1;
      return this;
    },
    toObject() {
      return { ...this };
    },
  };
  return doc;
}

async function runTests() {
  let passed = 0;
  async function test(name, fn) {
    if (typeof sosService._clearSosDedupCacheForTest === 'function') {
      sosService._clearSosDedupCacheForTest();
    }
    await fn();
    passed += 1;
    console.log(`  [PASS] ${name}`);
  }

  console.log('=== NHÓM 53 BACKEND TESTS: Safety Core P0 (P0-1, P0-2, P0-4) ===');

  // ==================== TASK 1 (P0-1) ====================
  await test('1.1 radarService.dispatchCandidates enqueues HERO_DISPATCH_ALERT to Watch 5 with valid ISO expiresAt string', async () => {
    const origRespFindOneAndUpdate = VolunteerResponse.findOneAndUpdate;
    const origFcmHeroPush = fcmService.sendHeroDispatchPush;
    const origEnqueue = watchRoutes.enqueueCommandForUser;

    const watchCalls = [];
    try {
      VolunteerResponse.findOneAndUpdate = async () => ({ _id: 'vr1' });
      fcmService.sendHeroDispatchPush = async () => ({ ok: true });
      watchRoutes.enqueueCommandForUser = (userId, action, payload, opts) => {
        watchCalls.push({ userId, action, payload, opts });
        return { ok: true };
      };

      const incident = {
        _id: 'inc-watch-53',
        victimId: 'u_victim',
        incidentType: 'SOS_MANUAL',
        severityLevel: 'P1_CRITICAL',
        exactLat: 10.7765,
        exactLng: 106.7009,
        approxAddress: 'Quận 1, TP.HCM',
      };
      await radarService.dispatchCandidates(incident, [
        { id: 'u_hero_1', distanceKm: 0.4, heroTier: 'TIER_1_BLS', skillMatchScore: 98 },
      ]);

      assert.strictEqual(watchCalls.length, 1, 'HERO_DISPATCH_ALERT must be enqueued on Watch 5');
      assert.strictEqual(watchCalls[0].userId, 'u_hero_1');
      assert.strictEqual(watchCalls[0].action, 'HERO_DISPATCH_ALERT');
      assert.strictEqual(typeof watchCalls[0].payload.expiresAt, 'string', 'expiresAt must be an ISO string');
      assert.ok(Number.isFinite(Date.parse(watchCalls[0].payload.expiresAt)), 'expiresAt must parse as valid date');
    } finally {
      VolunteerResponse.findOneAndUpdate = origRespFindOneAndUpdate;
      fcmService.sendHeroDispatchPush = origFcmHeroPush;
      watchRoutes.enqueueCommandForUser = origEnqueue;
    }
  });

  await test('1.2 radarService.broadcastSOS passes forceAllowWhileSos:true so omnichannel SOS runs even after victim.currentStatus="SOS"', async () => {
    const origUserFindById = User.findById;
    const origUserFind = User.find;
    const origIncidentFindOne = RescueIncident.findOne;
    const origIncidentCreate = RescueIncident.create;
    const origIncidentFindById = RescueIncident.findById;
    const origIncidentCount = RescueIncident.countDocuments;
    const origSyncRoom = chatService.syncIncidentRoomParticipants;
    const origGetDirectRoom = chatService.getOrCreateDirectRoom;
    const origCreateMsg = chatService.createMessage;
    const origBroadcastMsg = chatService.broadcastMessage;
    const origFindNearby = radarService.findNearbyVolunteers;
    const origDispatchCand = radarService.dispatchCandidates;
    const origGetGuardians = radarService.getGuardiansForVictim;
    const origGetDetails = radarService.getIncidentDetailsForBroadcast;
    const origSysLogCreate = SystemLog.create;
    const origAlertCreate = AlertEvent.create;
    const origEmergencyLogCreate = EmergencyLog.create;
    const origFriendFind = FriendConnection.find;
    const origGuardFind = GuardianRelationship.find;
    const origMedFindOne = MedicalProfile.findOne;

    const createdLogs = [];
    try {
      const victimDoc = makeMockUserDoc({
        _id: 'u_victim_sos',
        fullName: 'Nạn Nhân An',
        phoneNumber: '0908889999',
        currentStatus: 'SAFE',
      });
      const guardianDoc = makeMockUserDoc({
        _id: 'u_guard_sos',
        fullName: 'Người Bảo Hộ',
        phoneNumber: '0901112222',
        email: '',
      });

      User.findById = (id) => {
        if (String(id) === 'u_victim_sos') return chainableLean(victimDoc);
        if (String(id) === 'u_guard_sos') return chainableLean(guardianDoc);
        return chainableLean(null);
      };
      User.find = () => chainableLean([guardianDoc]);
      FriendConnection.find = () =>
        chainableLean([
          { requesterId: 'u_victim_sos', recipientId: 'u_guard_sos', status: 'ACCEPTED', relationshipType: 'GUARDIAN_SOS' },
        ]);
      GuardianRelationship.find = () => chainableLean([]);
      MedicalProfile.findOne = () => chainableLean(null);
      RescueIncident.findOne = () => chainableLean(null);
      RescueIncident.countDocuments = async () => 0;
      const savedIncident = {
        _id: 'inc-sos-53',
        victimId: 'u_victim_sos',
        incidentType: 'SOS_MANUAL',
        severityLevel: 'P1_CRITICAL',
        exactLat: 10.77,
        exactLng: 106.7,
        approxAddress: 'TP.HCM',
        shareToken: 'sharetok53',
        batteryLevel: 85,
        auditTrail: [],
        async save() { return this; },
        toObject() { return { ...this }; },
      };
      RescueIncident.create = async () => savedIncident;
      RescueIncident.findById = () => chainableLean(savedIncident);
      chatService.syncIncidentRoomParticipants = async () => ({ _id: 'room-inc-53' });
      chatService.getOrCreateDirectRoom = async () => ({ _id: 'room-dir-53' });
      chatService.createMessage = async () => ({ _id: 'msg-sos-53' });
      chatService.broadcastMessage = async () => {};
      radarService.findNearbyVolunteers = async () => [];
      radarService.dispatchCandidates = async () => {};
      radarService.getGuardiansForVictim = async () => [guardianDoc];
      radarService.getIncidentDetailsForBroadcast = async () => savedIncident;
      SystemLog.create = async (d) => d;
      let sosAlertDone = false;
      AlertEvent.create = async (d) => {
        if (d?.status === 'SOS_DISPATCHED') sosAlertDone = true;
        return { _id: 'ae1', ...d, toObject() { return this; } };
      };
      EmergencyLog.create = async (d) => {
        createdLogs.push(d);
        return { ...d, async save() { return this; }, toObject() { return this; } };
      };

      await radarService.broadcastSOS('u_victim_sos', 'SOS_MANUAL', 10.77, 106.7, {
        source: 'MANUAL_SOS',
      });

      // Wait for setImmediate background omnichannel trigger to finish completely before finally restores mocks
      for (let i = 0; i < 30 && !sosAlertDone; i += 1) {
        // eslint-disable-next-line no-await-in-loop
        await new Promise((r) => setTimeout(r, 25));
      }

      assert.strictEqual(victimDoc.currentStatus, 'SOS');
      assert.strictEqual(createdLogs.length, 1, 'broadcastSOS must trigger omnichannel EmergencyLog creation despite victim.currentStatus="SOS"');
    } finally {
      User.findById = origUserFindById;
      User.find = origUserFind;
      RescueIncident.findOne = origIncidentFindOne;
      RescueIncident.create = origIncidentCreate;
      RescueIncident.findById = origIncidentFindById;
      RescueIncident.countDocuments = origIncidentCount;
      chatService.syncIncidentRoomParticipants = origSyncRoom;
      chatService.getOrCreateDirectRoom = origGetDirectRoom;
      chatService.createMessage = origCreateMsg;
      chatService.broadcastMessage = origBroadcastMsg;
      radarService.findNearbyVolunteers = origFindNearby;
      radarService.dispatchCandidates = origDispatchCand;
      radarService.getGuardiansForVictim = origGetGuardians;
      radarService.getIncidentDetailsForBroadcast = origGetDetails;
      SystemLog.create = origSysLogCreate;
      AlertEvent.create = origAlertCreate;
      EmergencyLog.create = origEmergencyLogCreate;
      FriendConnection.find = origFriendFind;
      GuardianRelationship.find = origGuardFind;
      MedicalProfile.findOne = origMedFindOne;
    }
  });

  await test('1.3 sosService deduplicates same incidentId+OVERT within 60s, but NEVER blocks COVERT Duress PIN escalation on same incidentId', async () => {
    const origUserFindById = User.findById;
    const origUserFind = User.find;
    const origFriendFind = FriendConnection.find;
    const origGuardFind = GuardianRelationship.find;
    const origMedFindOne = MedicalProfile.findOne;
    const origIncidentFindById = RescueIncident.findById;
    const origEmergencyLogCreate = EmergencyLog.create;
    const origAlertCreate = AlertEvent.create;

    try {
      const victimDoc = makeMockUserDoc({ _id: 'u_dedup', currentStatus: 'SOS' });
      User.findById = () => chainableLean(victimDoc);
      User.find = () => chainableLean([]);
      FriendConnection.find = () => chainableLean([]);
      GuardianRelationship.find = () => chainableLean([]);
      MedicalProfile.findOne = () => chainableLean(null);
      RescueIncident.findById = () => chainableLean({ _id: 'inc-dedup-1', shareToken: 'tok1' });
      EmergencyLog.create = async (d) => ({ ...d, async save() { return this; }, toObject() { return this; } });
      AlertEvent.create = async (d) => ({ _id: 'ae', ...d, toObject() { return this; } });

      const io = makeFakeIo();
      const firstOvert = await sosService.triggerSosForUser(io, victimDoc, {
        incidentId: 'inc-dedup-1',
        covert: false,
        forceAllowWhileSos: true,
        skipRadarBroadcast: true,
      });
      assert.ok(firstOvert, 'First OVERT dispatch should succeed');

      const duplicateOvert = await sosService.triggerSosForUser(io, victimDoc, {
        incidentId: 'inc-dedup-1',
        covert: false,
        forceAllowWhileSos: true,
        skipRadarBroadcast: true,
      });
      assert.strictEqual(duplicateOvert, null, 'Duplicate OVERT dispatch for same incidentId within 60s must be deduplicated');

      const covertDuress = await sosService.triggerSosForUser(io, victimDoc, {
        incidentId: 'inc-dedup-1',
        incidentType: 'DURESS_PIN_COVERT',
        covert: true,
        forceAllowWhileSos: true,
        skipRadarBroadcast: true,
      });
      assert.ok(covertDuress, 'COVERT Duress PIN on same incidentId must NEVER be blocked by earlier OVERT dedup');
      assert.strictEqual(covertDuress.covert, true);
    } finally {
      User.findById = origUserFindById;
      User.find = origUserFind;
      FriendConnection.find = origFriendFind;
      GuardianRelationship.find = origGuardFind;
      MedicalProfile.findOne = origMedFindOne;
      RescueIncident.findById = origIncidentFindById;
      EmergencyLog.create = origEmergencyLogCreate;
      AlertEvent.create = origAlertCreate;
    }
  });

  await test('1.4 radarService.resolveIncident Duress PIN branch sends covert omnichannel SOS with forceAllowWhileSos:true', async () => {
    const origIncidentFindById = RescueIncident.findById;
    const origUserFindById = User.findById;
    const origUserFind = User.find;
    const origFriendFind = FriendConnection.find;
    const origGuardFind = GuardianRelationship.find;
    const origMedFindOne = MedicalProfile.findOne;
    const origSysLogCreate = SystemLog.create;
    const origEmergencyLogCreate = EmergencyLog.create;
    const origAlertCreate = AlertEvent.create;
    const origRespUpdateMany = VolunteerResponse.updateMany;
    const origRespFind = VolunteerResponse.find;

    const createdLogs = [];
    try {
      const hashedDuress = await bcrypt.hash('9999', 4);
      const hashedReal = await bcrypt.hash('1234', 4);
      const victimDoc = makeMockUserDoc({
        _id: 'u_duress_53',
        currentStatus: 'SOS',
        realPin: hashedReal,
        duressPin: hashedDuress,
      });
      const incidentDoc = {
        _id: 'inc-duress-53',
        victimId: 'u_duress_53',
        status: 'ACTIVE',
        exactLat: 10.77,
        exactLng: 106.7,
        approxAddress: 'Quận 1',
        shareToken: 'duress-tok',
        auditTrail: [],
        async save() { return this; },
        toObject() { return { ...this }; },
      };

      RescueIncident.findById = () => chainableLean(incidentDoc);
      User.findById = () => chainableLean(victimDoc);
      User.find = () => chainableLean([]);
      FriendConnection.find = () => chainableLean([]);
      GuardianRelationship.find = () => chainableLean([]);
      MedicalProfile.findOne = () => chainableLean(null);
      SystemLog.create = async (d) => d;
      VolunteerResponse.updateMany = async () => ({ modifiedCount: 0 });
      VolunteerResponse.find = () => chainableLean([]);
      let duressAlertDone = false;
      AlertEvent.create = async (d) => {
        if (d?.status === 'SOS_DISPATCHED') duressAlertDone = true;
        return { _id: 'ae', ...d, toObject() { return this; } };
      };
      EmergencyLog.create = async (d) => {
        createdLogs.push(d);
        return { ...d, async save() { return this; }, toObject() { return this; } };
      };

      const res = await radarService.resolveIncident('inc-duress-53', 'u_duress_53', {
        isFalseAlarm: true,
        pin: '9999',
      });

      for (let i = 0; i < 30 && !duressAlertDone; i += 1) {
        // eslint-disable-next-line no-await-in-loop
        await new Promise((r) => setTimeout(r, 25));
      }

      assert.strictEqual(res.deceptiveCancelSuccess, true);
      assert.strictEqual(createdLogs.length, 1, 'Duress PIN cancellation must trigger covert omnichannel SOS');
    } finally {
      RescueIncident.findById = origIncidentFindById;
      User.findById = origUserFindById;
      User.find = origUserFind;
      FriendConnection.find = origFriendFind;
      GuardianRelationship.find = origGuardFind;
      MedicalProfile.findOne = origMedFindOne;
      SystemLog.create = origSysLogCreate;
      VolunteerResponse.updateMany = origRespUpdateMany;
      VolunteerResponse.find = origRespFind;
      EmergencyLog.create = origEmergencyLogCreate;
      AlertEvent.create = origAlertCreate;
    }
  });

  // ==================== TASK 2 (P0-2) ====================
  await test('2.1 dispatchSosCancelledNotifications advances overdue nextDeadline & clears escalation fields to prevent 60s Dead-Man loop', async () => {
    const origUserFindById = User.findById;
    const origUserFindByIdAndUpdate = User.findByIdAndUpdate;
    const origEmergencyLogUpdateMany = EmergencyLog.updateMany;
    const origFriendFind = FriendConnection.find;
    const origGuardFind = GuardianRelationship.find;
    const origUserFind = User.find;
    const origAlertCreate = AlertEvent.create;

    let capturedUpdate = null;
    try {
      const now = new Date();
      const overdueDeadline = new Date(now.getTime() - 5 * 60 * 60 * 1000);
      const overdueUser = makeMockUserDoc({
        _id: 'u_deadman_loop',
        currentStatus: 'SOS',
        checkinStage: 'ESCALATED_SOS',
        nextDeadline: overdueDeadline,
        lastLevel4EscalationAt: new Date(now.getTime() - 3600 * 1000),
        vaultReleasedAt: new Date(now.getTime() - 1800 * 1000),
      });

      User.findById = () => chainableLean(overdueUser);
      User.findByIdAndUpdate = (_id, update) => {
        capturedUpdate = update.$set;
        return chainableLean({ ...overdueUser, ...update.$set });
      };
      EmergencyLog.updateMany = async () => ({ modifiedCount: 1 });
      FriendConnection.find = () => chainableLean([]);
      GuardianRelationship.find = () => chainableLean([]);
      User.find = () => chainableLean([]);
      AlertEvent.create = async (d) => ({ _id: 'ae', ...d, toObject() { return this; } });

      await sosService.dispatchSosCancelledNotifications(makeFakeIo(), {
        userId: 'u_deadman_loop',
        incidentId: 'inc-dm-1',
        isFalseAlarm: true,
      });

      assert.ok(capturedUpdate, 'User.findByIdAndUpdate must be called');
      assert.strictEqual(capturedUpdate.currentStatus, 'SAFE');
      assert.strictEqual(capturedUpdate.checkinStage, 'SAFE');
      assert.strictEqual(capturedUpdate.lastLevel4EscalationAt, null);
      assert.strictEqual(capturedUpdate.vaultReleasedAt, null);
      assert.ok(
        capturedUpdate.nextDeadline && new Date(capturedUpdate.nextDeadline).getTime() > now.getTime(),
        `Overdue nextDeadline must advance into the future, got: ${capturedUpdate.nextDeadline}`,
      );

      const nextEval = checkinPolicyService.evaluateCheckinEscalation(
        { ...overdueUser, ...capturedUpdate },
        new Date(now.getTime() + 60 * 1000),
      );
      assert.strictEqual(nextEval.stage, 'SAFE', 'Next 60s deadmanWorker tick must evaluate as SAFE (no infinite loop)');
    } finally {
      User.findById = origUserFindById;
      User.findByIdAndUpdate = origUserFindByIdAndUpdate;
      EmergencyLog.updateMany = origEmergencyLogUpdateMany;
      FriendConnection.find = origFriendFind;
      GuardianRelationship.find = origGuardFind;
      User.find = origUserFind;
      AlertEvent.create = origAlertCreate;
    }
  });

  await test('2.2 dispatchSosCancelledNotifications preserves future nextDeadline when manual SOS was cancelled early', async () => {
    const origUserFindById = User.findById;
    const origUserFindByIdAndUpdate = User.findByIdAndUpdate;
    const origEmergencyLogUpdateMany = EmergencyLog.updateMany;
    const origFriendFind = FriendConnection.find;
    const origGuardFind = GuardianRelationship.find;
    const origUserFind = User.find;
    const origAlertCreate = AlertEvent.create;

    let capturedUpdate = null;
    try {
      const now = new Date();
      const futureDeadline = new Date(now.getTime() + 8 * 60 * 60 * 1000);
      const earlyUser = makeMockUserDoc({
        _id: 'u_early_cancel',
        currentStatus: 'SOS',
        checkinStage: 'SAFE',
        nextDeadline: futureDeadline,
      });

      User.findById = () => chainableLean(earlyUser);
      User.findByIdAndUpdate = (_id, update) => {
        capturedUpdate = update.$set;
        return chainableLean({ ...earlyUser, ...update.$set });
      };
      EmergencyLog.updateMany = async () => ({ modifiedCount: 1 });
      FriendConnection.find = () => chainableLean([]);
      GuardianRelationship.find = () => chainableLean([]);
      User.find = () => chainableLean([]);
      AlertEvent.create = async (d) => ({ _id: 'ae', ...d, toObject() { return this; } });

      await sosService.dispatchSosCancelledNotifications(makeFakeIo(), {
        userId: 'u_early_cancel',
        isFalseAlarm: true,
      });

      assert.strictEqual(capturedUpdate.currentStatus, 'SAFE');
      assert.strictEqual(
        capturedUpdate.nextDeadline,
        undefined,
        'Future valid nextDeadline must NOT be overwritten when cancelling a non-overdue manual SOS',
      );
    } finally {
      User.findById = origUserFindById;
      User.findByIdAndUpdate = origUserFindByIdAndUpdate;
      EmergencyLog.updateMany = origEmergencyLogUpdateMany;
      FriendConnection.find = origFriendFind;
      GuardianRelationship.find = origGuardFind;
      User.find = origUserFind;
      AlertEvent.create = origAlertCreate;
    }
  });

  await test('2.3 chatService._extendUserSafetyDeadline uses applyActiveProofToUserDoc respecting SCHEDULED mode & quietHours', async () => {
    const origUserFindById = User.findById;
    try {
      const scheduledUser = makeMockUserDoc({
        _id: 'u_sched_53',
        checkinMode: 'SCHEDULED',
        checkinScheduleTimes: ['08:00', '20:00'],
        quietHoursStart: '23:00',
        quietHoursEnd: '06:00',
        timerIntervalMinutes: 60,
        lastLevel4EscalationAt: new Date(),
        vaultReleasedAt: new Date(),
      });
      User.findById = () => chainableLean(scheduledUser);

      const extended = await chatService._extendUserSafetyDeadline('u_sched_53', { confirmedBy: 'Mẹ Hoa' });
      assert.strictEqual(extended, true);
      assert.strictEqual(scheduledUser.lastLevel4EscalationAt, null);
      assert.strictEqual(scheduledUser.vaultReleasedAt, null);
      assert.strictEqual(scheduledUser.welfareConfirmedBy, 'Mẹ Hoa');
      assert.strictEqual(
        checkinPolicyService.isDateInQuietHours(scheduledUser.nextDeadline, '23:00', '06:00'),
        false,
        'Computed nextDeadline must respect quietHours and SCHEDULED slots',
      );
    } finally {
      User.findById = origUserFindById;
    }
  });

  await test('2.4 respondToFamilyCard(WELFARE_CONFIRMED) resets overdue target for verified guardian, rejects non-guardian (403) & preserves active SOS', async () => {
    const origMsgFindById = Message.findById;
    const origRoomFindById = ChatRoom.findById;
    const origRoomUpdate = ChatRoom.updateOne;
    const origUserFindById = User.findById;
    const origUserFind = User.find;
    const origFriendFind = FriendConnection.find;
    const origGuardFind = GuardianRelationship.find;
    const origAlertCreate = AlertEvent.create;

    try {
      const now = new Date();
      const targetUser = makeMockUserDoc({
        _id: 'u_target_wf',
        fullName: 'Ông Nội',
        currentStatus: 'WARNING',
        checkinStage: 'WELFARE_CHECK',
        nextDeadline: new Date(now.getTime() - 2 * 60 * 60 * 1000),
      });
      const guardianUser = makeMockUserDoc({ _id: 'u_guard_wf', fullName: 'Con Gái' });
      const outsiderUser = makeMockUserDoc({ _id: 'u_outsider_wf', fullName: 'Người Ngoài' });

      const roomDoc = {
        _id: 'room_fam_wf',
        roomType: 'GROUP',
        status: 'ACTIVE',
        participantIds: ['u_target_wf', 'u_guard_wf', 'u_outsider_wf'],
        responderIds: [],
      };
      const makeMsgDoc = () => ({
        _id: 'msg_wf_1',
        roomId: 'room_fam_wf',
        senderId: 'system',
        messageType: 'SAFETY_CARD',
        encryptedPayload: encryptMessagePayload({
          roomId: 'room_fam_wf',
          content: 'Hỏi thăm an toàn',
          metadata: {
            cardType: 'WELFARE_CHECK',
            targetUserId: 'u_target_wf',
            responses: [],
          },
        }),
        encryptionVersion: 1,
        createdAt: now,
        async save() { return this; },
        toObject() { return { ...this }; },
      });

      ChatRoom.findById = () => chainableLean(roomDoc);
      ChatRoom.updateOne = async () => ({ modifiedCount: 1 });
      User.findById = (id) => {
        if (String(id) === 'u_target_wf') return chainableLean(targetUser);
        if (String(id) === 'u_guard_wf') return chainableLean(guardianUser);
        if (String(id) === 'u_outsider_wf') return chainableLean(outsiderUser);
        return chainableLean(null);
      };
      User.find = () => chainableLean([guardianUser]);
      FriendConnection.find = () =>
        chainableLean([
          { requesterId: 'u_target_wf', recipientId: 'u_guard_wf', status: 'ACCEPTED', relationshipType: 'GUARDIAN_SOS' },
        ]);
      GuardianRelationship.find = () => chainableLean([]);
      AlertEvent.create = async (d) => ({ _id: 'ae', ...d, toObject() { return this; } });

      // (a) Non-guardian must be rejected with 403
      Message.findById = () => chainableLean(makeMsgDoc());
      await assert.rejects(
        () => chatService.respondToFamilyCard('u_outsider_wf', 'msg_wf_1', { action: 'WELFARE_CONFIRMED' }, makeFakeIo()),
        (err) => err.statusCode === 403,
        'Non-guardian must receive 403 on WELFARE_CONFIRMED',
      );

      // (b) Verified guardian resets overdue WARNING target to SAFE + emits CHECKIN_CONFIRMED_BY_GUARDIAN
      const io = makeFakeIo();
      Message.findById = () => chainableLean(makeMsgDoc());
      const resOk = await chatService.respondToFamilyCard('u_guard_wf', 'msg_wf_1', { action: 'WELFARE_CONFIRMED' }, io);
      assert.strictEqual(resOk.safetyDeadlineExtended, true);
      assert.strictEqual(targetUser.currentStatus, 'SAFE');
      assert.strictEqual(targetUser.checkinStage, 'SAFE');
      assert.ok(new Date(targetUser.nextDeadline).getTime() > now.getTime());
      assert.ok(
        io.emissions.some((e) => e.event === 'CHECKIN_CONFIRMED_BY_GUARDIAN'),
        'Must emit CHECKIN_CONFIRMED_BY_GUARDIAN',
      );

      // (c) Target already in active SOS must NOT be downgraded to SAFE by WELFARE_CONFIRMED
      targetUser.currentStatus = 'SOS';
      targetUser.checkinStage = 'ESCALATED_SOS';
      Message.findById = () => chainableLean(makeMsgDoc());
      const resSos = await chatService.respondToFamilyCard('u_guard_wf', 'msg_wf_1', { action: 'WELFARE_CONFIRMED' }, makeFakeIo());
      assert.strictEqual(resSos.safetyDeadlineExtended, false);
      assert.strictEqual(targetUser.currentStatus, 'SOS', 'Active SOS must remain SOS');
    } finally {
      Message.findById = origMsgFindById;
      ChatRoom.findById = origRoomFindById;
      ChatRoom.updateOne = origRoomUpdate;
      User.findById = origUserFindById;
      User.find = origUserFind;
      FriendConnection.find = origFriendFind;
      GuardianRelationship.find = origGuardFind;
      AlertEvent.create = origAlertCreate;
    }
  });

  // ==================== TASK 3 (P0-4) ====================
  await test('3.1 Unfriend & GUARDIAN_SOS downgrade symmetrically strip emergencyContacts (+84/0/email), revoke GuardianRelationship & sync both Family Rooms', async () => {
    const origConnFindById = FriendConnection.findById;
    const origConnDeleteOne = FriendConnection.deleteOne;
    const origUserFindById = User.findById;
    const origGuardUpdateMany = GuardianRelationship.updateMany;
    const origRoomUpdateMany = ChatRoom.updateMany;
    const origSyncFamily = chatService.syncFamilyRoomParticipants;

    try {
      const makeUserWithContact = (id, phone, email, peerContact) => {
        const enc = buildEncryptedUserSensitiveUpdate(id, { emergencyContacts: [peerContact] });
        return makeMockUserDoc({
          _id: id,
          phoneNumber: phone,
          email,
          ...enc,
        });
      };

      const alice = makeUserWithContact('u_alice_53', '0901111111', 'alice@test.vn', {
        name: 'Bob',
        phone: '+84902222222', // +84 format vs 0902222222!
        email: 'bob@test.vn',
        userId: null,
        verificationStatus: 'VERIFIED',
      });
      const bob = makeUserWithContact('u_bob_53', '0902222222', 'bob@test.vn', {
        name: 'Alice',
        phone: '0901111111',
        userId: 'u_alice_53',
        verificationStatus: 'VERIFIED',
      });

      const syncCalls = [];
      let revokedGuardCalls = 0;
      User.findById = (id) => {
        if (String(id) === 'u_alice_53') return chainableLean(alice);
        if (String(id) === 'u_bob_53') return chainableLean(bob);
        return chainableLean(null);
      };
      GuardianRelationship.updateMany = async () => {
        revokedGuardCalls += 1;
        return { modifiedCount: 1 };
      };
      ChatRoom.updateMany = async () => ({ modifiedCount: 1 });
      chatService.syncFamilyRoomParticipants = async (uid, _io, opts) => {
        syncCalls.push({ uid, removedUserId: opts?.removedUserId });
        return null;
      };

      // (a) Downgrade GUARDIAN_SOS -> CLOSE_FRIEND via updateConnection
      const connDoc = {
        _id: 'conn_ab_53',
        requesterId: 'u_alice_53',
        recipientId: 'u_bob_53',
        status: 'ACCEPTED',
        relationshipType: 'GUARDIAN_SOS',
        favoriteByUsers: [],
        async save() { return this; },
        toObject() { return { ...this }; },
      };
      FriendConnection.findById = () => chainableLean(connDoc);

      await friendService.updateConnection('u_alice_53', 'conn_ab_53', { relationshipType: 'CLOSE_FRIEND' });

      assert.strictEqual(decryptUserSensitivePayload(alice).emergencyContacts.length, 0, 'Alice ICE contact matching +84 phone must be removed');
      assert.strictEqual(decryptUserSensitivePayload(bob).emergencyContacts.length, 0, 'Bob ICE contact matching Alice must be removed');
      assert.ok(revokedGuardCalls >= 1, 'GuardianRelationship must be revoked');
      assert.ok(syncCalls.some((c) => c.uid === 'u_alice_53' && c.removedUserId === 'u_bob_53'));
      assert.ok(syncCalls.some((c) => c.uid === 'u_bob_53' && c.removedUserId === 'u_alice_53'));

      // (b) Re-seed & test removeConnection (unfriend)
      const encA2 = buildEncryptedUserSensitiveUpdate('u_alice_53', {
        emergencyContacts: [{ name: 'Bob', phone: '0902222222', userId: 'u_bob_53', verificationStatus: 'VERIFIED' }],
      });
      Object.assign(alice, encA2);
      syncCalls.length = 0;
      FriendConnection.deleteOne = async () => ({ deletedCount: 1 });
      await friendService.removeConnection('u_alice_53', 'conn_ab_53', makeFakeIo());
      assert.strictEqual(decryptUserSensitivePayload(alice).emergencyContacts.length, 0, 'removeConnection must strip ICE contact');
      assert.ok(syncCalls.some((c) => c.uid === 'u_alice_53' && c.removedUserId === 'u_bob_53'));
      assert.ok(syncCalls.some((c) => c.uid === 'u_bob_53' && c.removedUserId === 'u_alice_53'));
    } finally {
      FriendConnection.findById = origConnFindById;
      FriendConnection.deleteOne = origConnDeleteOne;
      User.findById = origUserFindById;
      GuardianRelationship.updateMany = origGuardUpdateMany;
      ChatRoom.updateMany = origRoomUpdateMany;
      chatService.syncFamilyRoomParticipants = origSyncFamily;
    }
  });

  await test('3.2 blockUser strips ICE, adds blockedHeroIds, excludes from resolveGuardiansForUser & findNearbyVolunteers; unblockUser pulls blockedHeroIds without restoring ICE', async () => {
    const origConnFindOne = FriendConnection.findOne;
    const origConnCreate = FriendConnection.create;
    const origConnFind = FriendConnection.find;
    const origConnDeleteOne = FriendConnection.deleteOne;
    const origUserFindById = User.findById;
    const origUserFind = User.find;
    const origUserUpdateOne = User.updateOne;
    const origGuardFind = GuardianRelationship.find;
    const origGuardUpdateMany = GuardianRelationship.updateMany;
    const origRoomUpdateMany = ChatRoom.updateMany;
    const origSyncFamily = chatService.syncFamilyRoomParticipants;
    const origRespFind = VolunteerResponse.find;

    try {
      const encAlice = buildEncryptedUserSensitiveUpdate('u_alice_blk', {
        emergencyContacts: [
          { name: 'Stalker Manual', phone: '+84909999999', email: 'bob@blk.vn', userId: null, verificationStatus: 'PENDING' },
          { name: 'Mom Safe', phone: '0908888888', userId: 'u_mom_safe', verificationStatus: 'VERIFIED' },
        ],
      });
      const alice = makeMockUserDoc({
        _id: 'u_alice_blk',
        phoneNumber: '0901000000',
        blockedHeroIds: [],
        ...encAlice,
      });
      const bob = makeMockUserDoc({
        _id: 'u_bob_blk',
        fullName: 'Blocked Hero',
        phoneNumber: '0909999999',
        email: 'bob@blk.vn',
        isHero: true,
        isKycVerified: true,
        isOnlineForRescue: true,
        lastKnownLocation: { lat: 10.7701, lng: 106.7001, updatedAt: new Date() },
      });
      const mom = makeMockUserDoc({ _id: 'u_mom_safe', fullName: 'Mẹ An Toàn', phoneNumber: '0908888888' });

      let blockedConn = null;
      const userUpdateCalls = [];
      FriendConnection.findOne = () => chainableLean(blockedConn);
      FriendConnection.create = async (doc) => {
        blockedConn = { _id: 'conn_blk', ...doc, async save() { return this; }, toObject() { return { ...this }; } };
        return blockedConn;
      };
      FriendConnection.deleteOne = async () => {
        blockedConn = null;
        return { deletedCount: 1 };
      };
      User.findById = (id) => {
        if (String(id) === 'u_alice_blk') return chainableLean(alice);
        if (String(id) === 'u_bob_blk') return chainableLean(bob);
        return chainableLean(null);
      };
      User.updateOne = async (filter, update) => {
        userUpdateCalls.push({ filter, update });
        if (update?.$addToSet?.blockedHeroIds) {
          if (!alice.blockedHeroIds.includes(update.$addToSet.blockedHeroIds)) {
            alice.blockedHeroIds.push(update.$addToSet.blockedHeroIds);
          }
        }
        if (update?.$pull?.blockedHeroIds) {
          alice.blockedHeroIds = alice.blockedHeroIds.filter((x) => x !== update.$pull.blockedHeroIds);
        }
        return { modifiedCount: 1 };
      };
      GuardianRelationship.updateMany = async () => ({ modifiedCount: 0 });
      ChatRoom.updateMany = async () => ({ modifiedCount: 1 });
      chatService.syncFamilyRoomParticipants = async () => null;

      await friendService.blockUser('u_alice_blk', 'u_bob_blk', makeFakeIo());

      const remainingIce = decryptUserSensitivePayload(alice).emergencyContacts;
      assert.strictEqual(remainingIce.length, 1, 'Blocked user manual ICE contact must be removed');
      assert.strictEqual(remainingIce[0].userId, 'u_mom_safe');
      assert.ok(alice.blockedHeroIds.includes('u_bob_blk'), 'blockUser must add target to blockedHeroIds');

      // Even if a stale emergencyContact or GuardianRelationship exists, resolveGuardiansForUser MUST exclude BLOCKED peer!
      const encStale = buildEncryptedUserSensitiveUpdate('u_alice_blk', {
        emergencyContacts: [
          { name: 'Stale Bob Phone', phone: '+84909999999', verificationStatus: 'PENDING' },
          { name: 'Mom Safe', phone: '0908888888', userId: 'u_mom_safe', verificationStatus: 'VERIFIED' },
        ],
      });
      Object.assign(alice, encStale);
      FriendConnection.find = () =>
        chainableLean([
          { requesterId: 'u_alice_blk', recipientId: 'u_bob_blk', status: 'BLOCKED', relationshipType: 'CLOSE_FRIEND' },
          { requesterId: 'u_alice_blk', recipientId: 'u_mom_safe', status: 'ACCEPTED', relationshipType: 'GUARDIAN_SOS' },
        ]);
      GuardianRelationship.find = () =>
        chainableLean([{ requesterId: 'u_alice_blk', guardianId: 'u_bob_blk', status: 'ACTIVE' }]);
      User.find = () => chainableLean([bob, mom]);

      const resolved = await guardianResolverService.resolveGuardiansForUser('u_alice_blk');
      const resolvedIds = resolved.map((g) => g.userId);
      assert.ok(!resolvedIds.includes('u_bob_blk'), 'Blocked peer must NEVER appear in resolveGuardiansForUser');
      assert.ok(!resolved.some((g) => String(g.phone).includes('909999999')), 'Blocked peer phone must NEVER appear');
      assert.ok(resolvedIds.includes('u_mom_safe'), 'Legitimate guardian Mom must still be resolved');

      // findNearbyVolunteers must exclude blocked user via FriendConnection(BLOCKED) even if blockedHeroIds were cleared!
      alice.blockedHeroIds = [];
      VolunteerResponse.find = () => chainableLean([]);
      let capturedQuery = null;
      User.find = (q) => {
        capturedQuery = q;
        const nin = q?._id?.$nin || [];
        return chainableLean(nin.includes('u_bob_blk') ? [] : [bob]);
      };
      const nearby = await radarService.findNearbyVolunteers(10.77, 106.7, 'u_alice_blk', 2.0);
      assert.ok(capturedQuery?._id?.$nin?.includes('u_bob_blk'), 'findNearbyVolunteers must add BLOCKED FriendConnection peer to $nin');
      assert.strictEqual(nearby.length, 0);

      // unblockUser removes from blockedHeroIds without restoring friendship/ICE
      alice.blockedHeroIds = ['u_bob_blk'];
      Object.assign(alice, buildEncryptedUserSensitiveUpdate('u_alice_blk', { emergencyContacts: [] }));
      await friendService.unblockUser('u_alice_blk', 'u_bob_blk');
      assert.ok(!alice.blockedHeroIds.includes('u_bob_blk'), 'unblockUser must pull from blockedHeroIds');
      assert.strictEqual(decryptUserSensitivePayload(alice).emergencyContacts.length, 0, 'unblockUser must not restore ICE');
    } finally {
      FriendConnection.findOne = origConnFindOne;
      FriendConnection.create = origConnCreate;
      FriendConnection.find = origConnFind;
      FriendConnection.deleteOne = origConnDeleteOne;
      User.findById = origUserFindById;
      User.find = origUserFind;
      User.updateOne = origUserUpdateOne;
      GuardianRelationship.find = origGuardFind;
      GuardianRelationship.updateMany = origGuardUpdateMany;
      ChatRoom.updateMany = origRoomUpdateMany;
      chatService.syncFamilyRoomParticipants = origSyncFamily;
      VolunteerResponse.find = origRespFind;
    }
  });

  await test('3.3 Upgrading CLOSE_FRIEND -> GUARDIAN_SOS requires 2-way consent via pendingRelationshipType + respondToRequest', async () => {
    const origUserFindById = User.findById;
    const origConnFindOne = FriendConnection.findOne;
    const origConnFindById = FriendConnection.findById;
    const origGetDirectRoom = chatService.getOrCreateDirectRoom;
    const origCreateMsg = chatService.createMessage;
    const origBroadcastMsg = chatService.broadcastMessage;
    const origSyncFamily = chatService.syncFamilyRoomParticipants;

    try {
      const alice = makeMockUserDoc({
        _id: 'u_alice_up',
        fullName: 'Alice',
        phoneNumber: '0901111111',
        safeId: 'SS-ALICE1',
      });
      const bob = makeMockUserDoc({
        _id: 'u_bob_up',
        fullName: 'Bob',
        phoneNumber: '0902222222',
        safeId: 'SS-BOB222',
      });

      const conn = {
        _id: 'conn_up_53',
        requesterId: 'u_alice_up',
        recipientId: 'u_bob_up',
        pairKey: 'u_alice_up::u_bob_up',
        status: 'ACCEPTED',
        relationshipType: 'CLOSE_FRIEND',
        pendingRelationshipType: null,
        pendingUpgradeBy: null,
        pendingUpgradeAt: null,
        favoriteByUsers: [],
        async save() { return this; },
        toObject() { return { ...this }; },
      };

      User.findById = (id) => {
        if (String(id) === 'u_alice_up') return chainableLean(alice);
        if (String(id) === 'u_bob_up') return chainableLean(bob);
        return chainableLean(null);
      };
      FriendConnection.findOne = () => chainableLean(conn);
      FriendConnection.findById = () => chainableLean(conn);
      chatService.getOrCreateDirectRoom = async () => ({ _id: 'room_up_53' });
      chatService.createMessage = async () => ({ _id: 'sys_up_53' });
      chatService.broadcastMessage = async () => {};
      chatService.syncFamilyRoomParticipants = async () => null;

      // (a) Bob tries unilateral upgrade via sendRequest -> must stay CLOSE_FRIEND & mark pending
      const io = makeFakeIo();
      const reqRes = await friendService.sendRequest(
        'u_bob_up',
        { targetUserId: 'u_alice_up', relationshipType: 'GUARDIAN_SOS' },
        io,
      );
      assert.strictEqual(conn.relationshipType, 'CLOSE_FRIEND', 'Unilateral upgrade must NOT overwrite relationshipType');
      assert.strictEqual(conn.pendingRelationshipType, 'GUARDIAN_SOS');
      assert.strictEqual(conn.pendingUpgradeBy, 'u_bob_up');
      assert.strictEqual(reqRes.upgradePending, true);
      assert.strictEqual(decryptUserSensitivePayload(alice).emergencyContacts.length, 0, 'Must NOT inject into Alice emergencyContacts before consent');

      // (b) Bob cannot self-approve his own upgrade request
      await assert.rejects(
        () => friendService.respondToRequest('u_bob_up', { connectionId: 'conn_up_53', action: 'ACCEPT' }, io),
        (err) => err.statusCode === 403,
        'Requester must NOT self-approve their own GUARDIAN_SOS upgrade',
      );

      // (c) Alice accepts -> now officially GUARDIAN_SOS & synced both ways!
      await friendService.respondToRequest('u_alice_up', { connectionId: 'conn_up_53', action: 'ACCEPT' }, io);
      assert.strictEqual(conn.relationshipType, 'GUARDIAN_SOS');
      assert.strictEqual(conn.pendingRelationshipType, null);
      assert.strictEqual(conn.pendingUpgradeBy, null);
      assert.strictEqual(decryptUserSensitivePayload(alice).emergencyContacts.length, 1);
      assert.strictEqual(decryptUserSensitivePayload(bob).emergencyContacts.length, 1);

      // (d) Downgrade back and test updateConnection also requires 2-way consent
      conn.relationshipType = 'CLOSE_FRIEND';
      Object.assign(alice, buildEncryptedUserSensitiveUpdate('u_alice_up', { emergencyContacts: [] }));
      const updRes = await friendService.updateConnection('u_bob_up', 'conn_up_53', { relationshipType: 'GUARDIAN_SOS' });
      assert.strictEqual(conn.relationshipType, 'CLOSE_FRIEND', 'updateConnection must NOT unilaterally upgrade to GUARDIAN_SOS');
      assert.strictEqual(conn.pendingRelationshipType, 'GUARDIAN_SOS');
      assert.strictEqual(conn.pendingUpgradeBy, 'u_bob_up');
      assert.strictEqual(updRes.upgradePending, true);
    } finally {
      User.findById = origUserFindById;
      FriendConnection.findOne = origConnFindOne;
      FriendConnection.findById = origConnFindById;
      chatService.getOrCreateDirectRoom = origGetDirectRoom;
      chatService.createMessage = origCreateMsg;
      chatService.broadcastMessage = origBroadcastMsg;
      chatService.syncFamilyRoomParticipants = origSyncFamily;
    }
  });

  console.log(`ALL ${passed} NHÓM 53 BACKEND TESTS PASSED!`);
}

runTests()
  .then(() => {
    process.exit(0);
  })
  .catch((err) => {
    console.error('Nhóm 53 Backend test suite FAILED:', err);
    process.exit(1);
  });
