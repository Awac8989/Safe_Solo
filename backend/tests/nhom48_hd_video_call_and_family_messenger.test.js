/* eslint-disable no-console */
const assert = require('assert');
const fs = require('fs');
const path = require('path');

const User = require('../src/models/User');
const ChatRoom = require('../src/models/ChatRoom');
const Message = require('../src/models/Message');
const FriendConnection = require('../src/models/FriendConnection');
const GuardianRelationship = require('../src/models/GuardianRelationship');

const chatService = require('../src/services/chatService');
const callRoutes = require('../src/routes/callRoutes');
const chatRoutes = require('../src/routes/chatRoutes');
const { encryptMessagePayload } = require('../src/lib/sensitivePayloadCodec');

function chainableLean(result) {
  let current = result;
  return {
    lean: async () => current,
    select() { return this; },
    sort(spec) {
      if (Array.isArray(current) && spec) {
        if (spec.createdAt) {
          current = [...current].sort(
            (a, b) => (new Date(a.createdAt || 0) - new Date(b.createdAt || 0)) * spec.createdAt,
          );
        } else if (spec.updatedAt) {
          current = [...current].sort(
            (a, b) => (new Date(a.updatedAt || 0) - new Date(b.updatedAt || 0)) * spec.updatedAt,
          );
        }
      }
      return this;
    },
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
  const onlineRooms = new Map();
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
    sockets: { adapter: { rooms: onlineRooms } },
    setOnlineUser(uid) {
      onlineRooms.set(`user:${uid}`, new Set([`sock_${uid}`]));
    },
    to(room) {
      return makeEmitter([room]);
    },
  };
}

async function runTests() {
  console.log('=== Nhóm 48: SafeCall HD 2.0 (WebRTC/Camera2) & Family Messenger Interaction ===');
  let passed = 0;

  async function test(name, fn) {
    try {
      await fn();
      passed += 1;
      console.log(`  [PASS] ${name}`);
    } catch (err) {
      console.error(`  [FAIL] ${name}:`, err.message);
      throw err;
    }
  }

  // 1. callRoutes ICE servers + TURN HMAC generator + HD Video Quality presets
  await test('1. callRoutes provides STUN/TURN ICE builder & 3 HD video presets (SD/HD/ULTRA)', async () => {
    const { VIDEO_QUALITY_PRESETS: presets, buildIceServers } = callRoutes._internals;
    assert.ok(presets.SD && presets.HD && presets.ULTRA, 'Must define SD, HD, ULTRA presets');
    assert.strictEqual(presets.HD.width, 1280);
    assert.strictEqual(presets.HD.height, 720);
    assert.strictEqual(presets.HD.fps, 30);
    assert.strictEqual(presets.ULTRA.width, 1920);
    assert.strictEqual(presets.ULTRA.height, 1080);

    const prevTurnUrl = process.env.TURN_URL;
    const prevTurnSecret = process.env.TURN_SECRET;
    try {
      process.env.TURN_URL = 'turn:turn.safesolo.example:3478?transport=udp';
      process.env.TURN_SECRET = 'nhom48-test-secret';
      const iceServers = buildIceServers('user-alpha');
      assert.ok(iceServers.length >= 4, 'Must include STUN servers plus HMAC TURN server');
      const turnEntry = iceServers.find((s) => String(s.urls || '').includes('turn:'));
      assert.ok(turnEntry, 'Must include TURN entry');
      assert.ok(turnEntry.username.endsWith(':user-alpha'), 'HMAC TURN username must include userId');
      assert.ok(turnEntry.credential && turnEntry.credential.length > 10, 'HMAC TURN credential must be non-empty');
    } finally {
      if (prevTurnUrl === undefined) delete process.env.TURN_URL;
      else process.env.TURN_URL = prevTurnUrl;
      if (prevTurnSecret === undefined) delete process.env.TURN_SECRET;
      else process.env.TURN_SECRET = prevTurnSecret;
    }

    const iceRoute = callRoutes.stack.find((l) => l.route && l.route.path === '/ice-servers');
    assert.ok(iceRoute, 'GET /api/calls/ice-servers must be registered');
  });

  // 2. socketServer WebRTC signaling events + single deduplicated call:accepted + volatile video relay
  await test('2. socketServer supports WebRTC offer/answer/ice/quality_mode & volatile HD frames', async () => {
    const src = fs.readFileSync(path.join(__dirname, '../src/sockets/socketServer.js'), 'utf8');
    assert.ok(src.includes("socket.on('call:webrtc_offer'"), 'Must relay call:webrtc_offer');
    assert.ok(src.includes("socket.on('call:webrtc_answer'"), 'Must relay call:webrtc_answer');
    assert.ok(src.includes("socket.on('call:webrtc_ice'"), 'Must relay call:webrtc_ice');
    assert.ok(src.includes("socket.on('call:quality_mode'"), 'Must relay call:quality_mode');
    assert.ok(src.includes('socket.volatile'), 'Must use socket.volatile for live video/audio fallback frames');
    assert.ok(src.includes('frameBytes'), 'Must relay binary frameBytes without Base64 overhead');
  });

  // 3. chatRoutes static route registration before /:roomId
  await test('3. chatRoutes mounts /family-hub and /family-card/:messageId/respond before /:roomId', async () => {
    const paths = chatRoutes.stack
      .filter((l) => l.route)
      .map((l) => `${Object.keys(l.route.methods)[0].toUpperCase()} ${l.route.path}`);
    const hubIdx = paths.indexOf('GET /family-hub');
    const respondIdx = paths.indexOf('POST /family-card/:messageId/respond');
    const dynamicIdx = paths.indexOf('GET /:roomId/messages');
    assert.ok(hubIdx >= 0, 'GET /family-hub must be registered');
    assert.ok(respondIdx >= 0, 'POST /family-card/:messageId/respond must be registered');
    assert.ok(hubIdx < dynamicIdx && respondIdx < dynamicIdx, 'Static family routes must precede /:roomId');
  });

  // 4. syncFamilyRoomParticipants & getOrCreateFamilyRoom unify GUARDIAN_SOS peers into 1 shared Family Room
  await test('4. syncFamilyRoomParticipants unifies all GUARDIAN_SOS & GuardianRelationship members into 1 shared Family Room', async () => {
    const origFriendFind = FriendConnection.find;
    const origGuardFind = GuardianRelationship.find;
    const origRoomFind = ChatRoom.find;
    const origRoomCreate = ChatRoom.create;
    const origUserFindById = User.findById;
    const origUserFind = User.find;
    const origMsgCount = Message.countDocuments;

    const storedRooms = [];
    try {
      FriendConnection.find = () =>
        chainableLean([
          { requesterId: 'u_child', recipientId: 'u_mom', status: 'ACCEPTED', relationshipType: 'GUARDIAN_SOS' },
          { requesterId: 'u_dad', recipientId: 'u_child', status: 'ACCEPTED', relationshipType: 'GUARDIAN_SOS' },
        ]);
      GuardianRelationship.find = () => chainableLean([]);
      User.findById = (id) => chainableLean({ _id: id, fullName: `User ${id}`, emergencyContacts: [] });
      User.find = () => chainableLean([]);
      Message.countDocuments = async () => 0;

      ChatRoom.find = (query) => {
        const matched = storedRooms.filter((r) => {
          if (query?.roomType && r.roomType !== query.roomType) return false;
          const inList = query?.participantIds?.$in;
          if (Array.isArray(inList)) {
            return r.participantIds.some((pid) => inList.includes(pid));
          }
          return true;
        });
        return chainableLean(matched);
      };
      ChatRoom.create = async (doc) => {
        const created = {
          _id: `fam-room-${storedRooms.length + 1}`,
          ...doc,
          updatedAt: new Date(),
          markModified() {},
          async save() { return this; },
          toObject() { return { ...this }; },
        };
        storedRooms.push(created);
        return created;
      };

      const io = makeFakeIo();
      const roomForChild = await chatService.getOrCreateFamilyRoom('u_child', io);
      assert.strictEqual(roomForChild.roomType, 'GROUP');
      assert.strictEqual(roomForChild.metadata.isFamilyCircle, true);
      assert.deepStrictEqual(
        [...roomForChild.participantIds].sort(),
        ['u_child', 'u_dad', 'u_mom'],
        'Family room must include all 3 family members instead of 1-person stub',
      );

      // Second call from u_mom must reuse the exact same shared room!
      const roomForMom = await chatService.getOrCreateFamilyRoom('u_mom', io);
      assert.strictEqual(roomForMom._id, roomForChild._id, 'Mom and Child must share ONE canonical Family Room');
      assert.strictEqual(storedRooms.length, 1, 'Must not create duplicate family rooms');
    } finally {
      FriendConnection.find = origFriendFind;
      GuardianRelationship.find = origGuardFind;
      ChatRoom.find = origRoomFind;
      ChatRoom.create = origRoomCreate;
      User.findById = origUserFindById;
      User.find = origUserFind;
      Message.countDocuments = origMsgCount;
    }
  });

  // 5. getFamilyMessengerHub & getInbox enrich participants, onlineCount, peaceScore & Welfare Alerts
  await test('5. getFamilyMessengerHub returns enriched familyRoom, live members, onlineCount & Welfare alerts', async () => {
    const origSync = chatService.syncFamilyRoomParticipants;
    const origRoomFind = ChatRoom.find;
    const origFriendFind = FriendConnection.find;
    const origUserFind = User.find;
    const origUserFindById = User.findById;
    const origMsgFindOne = Message.findOne;
    const origMsgCount = Message.countDocuments;
    const origGuardFind = GuardianRelationship.find;

    try {
      const famRoom = {
        _id: 'room_fam_1',
        roomType: 'GROUP',
        title: 'Gia đình SafeSolo',
        participantIds: ['u_child', 'u_mom', 'u_dad'],
        responderIds: [],
        status: 'ACTIVE',
        metadata: { isFamilyCircle: true },
        updatedAt: new Date(),
        toObject() { return { ...this }; },
      };

      chatService.syncFamilyRoomParticipants = async () => famRoom;
      ChatRoom.find = (q) => {
        if (q?.roomType === 'INCIDENT') return chainableLean([]);
        return chainableLean([famRoom]);
      };
      FriendConnection.find = () =>
        chainableLean([
          { _id: 'fc1', requesterId: 'u_child', recipientId: 'u_mom', status: 'ACCEPTED', relationshipType: 'GUARDIAN_SOS' },
          { _id: 'fc2', requesterId: 'u_child', recipientId: 'u_dad', status: 'ACCEPTED', relationshipType: 'GUARDIAN_SOS' },
        ]);
      GuardianRelationship.find = () => chainableLean([]);
      User.findById = (id) => chainableLean({ _id: id, fullName: 'Con An', emergencyContacts: [] });
      User.find = () =>
        chainableLean([
          { _id: 'u_child', fullName: 'Con An', currentStatus: 'SAFE', checkinStage: 'SAFE', batteryLevel: 90 },
          { _id: 'u_mom', fullName: 'Mẹ Hoa', currentStatus: 'SAFE', checkinStage: 'SAFE', batteryLevel: 82 },
          { _id: 'u_dad', fullName: 'Bố Minh', currentStatus: 'WARNING', checkinStage: 'WELFARE_CHECK', batteryLevel: 44 },
        ]);
      Message.findOne = () => chainableLean(null);
      Message.countDocuments = async () => 2;

      const io = makeFakeIo();
      io.setOnlineUser('u_child');
      io.setOnlineUser('u_mom');

      const hub = await chatService.getFamilyMessengerHub('u_child', io);
      assert.strictEqual(hub.familyRoom.isFamilyRoom, true);
      assert.strictEqual(hub.memberCount, 3);
      assert.strictEqual(hub.onlineCount, 2);
      assert.strictEqual(hub.members.length, 2, 'members excludes self and lists Mom & Dad');
      assert.strictEqual(hub.peaceScore, 80, 'WARNING member reduces peace score from 100 to 80');
      assert.strictEqual(hub.activeWelfareAlerts.length, 1);
      assert.strictEqual(hub.activeWelfareAlerts[0].fullName, 'Bố Minh');
    } finally {
      chatService.syncFamilyRoomParticipants = origSync;
      ChatRoom.find = origRoomFind;
      FriendConnection.find = origFriendFind;
      User.find = origUserFind;
      User.findById = origUserFindById;
      Message.findOne = origMsgFindOne;
      Message.countDocuments = origMsgCount;
      GuardianRelationship.find = origGuardFind;
    }
  });

  // 6. respondToFamilyCard saves deduplicated encrypted response, extends Dead-Man deadline & emits family:card_updated
  await test('6. respondToFamilyCard persists response, marks MED_TAKEN completed, extends deadline & broadcasts Socket event', async () => {
    const origMsgFindById = Message.findById;
    const origRoomFindById = ChatRoom.findById;
    const origRoomUpdate = ChatRoom.updateOne;
    const origUserFindById = User.findById;

    let savedDeadline = null;
    try {
      const roomDoc = {
        _id: 'room_fam_1',
        roomType: 'GROUP',
        status: 'ACTIVE',
        participantIds: ['u_child', 'u_mom'],
        responderIds: [],
      };
      const initialEncrypted = encryptMessagePayload({
        roomId: 'room_fam_1',
        content: 'Nhắc mẹ uống thuốc huyết áp',
        metadata: {
          cardType: 'MEDICATION_REMINDER',
          medicationName: 'Thuốc huyết áp sáng',
          completed: false,
          responses: [],
        },
      });
      const msgDoc = {
        _id: 'msg_med_1',
        roomId: 'room_fam_1',
        senderId: 'u_child',
        messageType: 'SAFETY_CARD',
        content: '',
        metadata: null,
        encryptedPayload: initialEncrypted,
        encryptionVersion: 1,
        createdAt: new Date(),
        async save() { return this; },
        toObject() { return { ...this }; },
      };
      const momUser = {
        _id: 'u_mom',
        fullName: 'Mẹ Hoa',
        timerIntervalMinutes: 720,
        currentStatus: 'WARNING',
        checkinStage: 'WELFARE_CHECK',
        async save() {
          savedDeadline = this.nextDeadline;
          return this;
        },
      };

      Message.findById = async () => msgDoc;
      ChatRoom.findById = async () => roomDoc;
      ChatRoom.updateOne = async () => ({ modifiedCount: 1 });
      User.findById = (id) => {
        const p = Promise.resolve(id === 'u_mom' ? momUser : null);
        return {
          lean: async () => (id === 'u_mom' ? { _id: 'u_mom', fullName: 'Mẹ Hoa' } : { _id: 'u_child', fullName: 'Con An' }),
          then: (resolve, reject) => p.then(resolve, reject),
          catch: (onReject) => p.catch(onReject),
        };
      };

      const io = makeFakeIo();
      const res = await chatService.respondToFamilyCard(
        'u_mom',
        'msg_med_1',
        { action: 'MED_TAKEN', label: 'Đã uống thuốc xong 💊' },
        io,
      );

      assert.strictEqual(res.safetyDeadlineExtended, true, 'MED_TAKEN must extend user Dead-Man deadline');
      assert.ok(savedDeadline instanceof Date, 'User nextDeadline must be saved');
      assert.strictEqual(momUser.currentStatus, 'SAFE');
      assert.strictEqual(momUser.checkinStage, 'SAFE');
      assert.strictEqual(res.message.metadata.completed, true);
      assert.strictEqual(res.message.metadata.responses.length, 1);
      assert.strictEqual(res.message.metadata.responses[0].userName, 'Mẹ Hoa');

      const cardEvent = io.emissions.find((e) => e.event === 'family:card_updated');
      assert.ok(cardEvent, 'Must emit family:card_updated over Socket.IO');
      assert.ok(cardEvent.targets.includes('room_fam_1'));
      assert.ok(cardEvent.targets.includes('user:u_child'));
      assert.ok(cardEvent.targets.includes('user:u_mom'));
    } finally {
      Message.findById = origMsgFindById;
      ChatRoom.findById = origRoomFindById;
      ChatRoom.updateOne = origRoomUpdate;
      User.findById = origUserFindById;
    }
  });

  // 7. formatPreviewText covers all 7 Family Safety Cards + deadmanWorker fixes targetName/targetPhone & posts WELFARE_CHECK card
  await test('7. formatPreviewText covers all 7 Family Cards & deadmanWorker posts WELFARE_CHECK with targetName/targetPhone', async () => {
    assert.ok(
      chatService.formatPreviewText({ messageType: 'SAFETY_CARD', metadata: { cardType: 'FAMILY_ROLLCALL' } }).includes('Điểm danh'),
    );
    assert.ok(
      chatService.formatPreviewText({ messageType: 'SAFETY_CARD', content: 'Mẹ ăn cơm chưa?', metadata: { cardType: 'CARE_PING' } }).includes('Hỏi thăm'),
    );
    assert.ok(
      chatService.formatPreviewText({ messageType: 'SAFETY_CARD', metadata: { cardType: 'MEDICATION_REMINDER', medicationName: 'Amlodipine' } }).includes('Amlodipine'),
    );
    assert.ok(
      chatService.formatPreviewText({ messageType: 'SAFETY_CARD', metadata: { cardType: 'MEDICATION_TAKEN', medicationName: 'Amlodipine' } }).includes('Đã uống thuốc'),
    );
    assert.ok(
      chatService.formatPreviewText({ messageType: 'SAFETY_CARD', content: 'Đã về nhà', metadata: { cardType: 'FAMILY_STATUS_PULSE' } }).includes('Đã về nhà'),
    );
    assert.ok(
      chatService.formatPreviewText({ messageType: 'SAFETY_CARD', metadata: { cardType: 'WELFARE_CHECK' } }).includes('hỏi thăm'),
    );
    assert.ok(
      chatService.formatPreviewText({ messageType: 'SAFETY_CARD', metadata: { cardType: 'SOS_EMERGENCY_CARD' } }).includes('KHẨN CẤP SOS'),
    );

    const workerSrc = fs.readFileSync(path.join(__dirname, '../src/workers/deadmanWorker.js'), 'utf8');
    assert.ok(workerSrc.includes('targetName: user.fullName'), 'deadmanWorker must include targetName');
    assert.ok(workerSrc.includes('targetPhone: user.phoneNumber'), 'deadmanWorker must include targetPhone');
    assert.ok(workerSrc.includes("cardType: 'WELFARE_CHECK'"), 'deadmanWorker must post WELFARE_CHECK card into family chat');
  });

  console.log(`ALL ${passed} NHÓM 48 BACKEND TESTS PASSED!`);
}

runTests().catch((err) => {
  console.error('Nhóm 48 Backend test suite FAILED:', err);
  process.exit(1);
});
