/* eslint-disable no-console */
const assert = require('assert');
const EventEmitter = require('events');

const FriendConnection = require('../src/models/FriendConnection');
const ChatRoom = require('../src/models/ChatRoom');
const User = require('../src/models/User');
const SafeMoment = require('../src/models/SafeMoment');
const SoloCareChatLog = require('../src/models/SoloCareChatLog');

const friendService = require('../src/services/friendService');
const chatService = require('../src/services/chatService');
const soloCareAiService = require('../src/services/soloCareAiService');
const momentController = require('../src/controllers/momentController');
const { errorHandler } = require('../src/middleware/errorHandler');
const http = require('http');
const { AppError } = require('../src/lib/errors');
const { initializeSocket } = require('../src/sockets/socketServer');

function chainableLean(result) {
  return {
    lean: async () => result,
    select() { return this; },
    sort() { return this; },
    limit() { return this; },
    then(resolve, reject) {
      return Promise.resolve(result).then(resolve, reject);
    },
  };
}

async function runTests() {
  console.log('=== Nhóm 44: Strict Mutual-Friendship Gate & SoloCare Clinical Voice AI Verification ===');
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

  // In-memory stub store for FriendConnection, ChatRoom, User, SafeMoment
  const connections = new Map(); // pairKey -> doc
  const rooms = new Map(); // roomId -> doc
  const users = new Map(); // userId -> doc
  const moments = new Map(); // momentId -> doc

  const origConnFindOne = FriendConnection.findOne;
  const origConnFind = FriendConnection.find;
  const origConnFindById = FriendConnection.findById;
  const origConnDeleteOne = FriendConnection.deleteOne;
  const origConnCreate = FriendConnection.create;
  const origRoomFindOne = ChatRoom.findOne;
  const origRoomFindById = ChatRoom.findById;
  const origRoomCreate = ChatRoom.create;
  const origRoomUpdateMany = ChatRoom.updateMany;
  const origUserFind = User.find;
  const origUserFindById = User.findById;
  const origMomentFindById = SafeMoment.findById;

  function makePairKey(a, b) {
    return [String(a).trim(), String(b).trim()].sort().join('::');
  }

  function installStubs() {
    FriendConnection.findOne = (query = {}) => {
      let found = null;
      if (query.pairKey) {
        const doc = connections.get(query.pairKey) || null;
        if (doc && (!query.status || doc.status === query.status)) {
          found = doc;
        }
      }
      return chainableLean(found);
    };

    FriendConnection.find = (query = {}) => {
      const results = [];
      for (const doc of connections.values()) {
        if (query.status && doc.status !== query.status) continue;
        if (Array.isArray(query.$or)) {
          const matched = query.$or.some(
            (cond) =>
              (cond.requesterId && doc.requesterId === cond.requesterId) ||
              (cond.recipientId && doc.recipientId === cond.recipientId),
          );
          if (!matched) continue;
        }
        results.push(doc);
      }
      return chainableLean(results);
    };

    FriendConnection.findById = async (id) => {
      for (const doc of connections.values()) {
        if (String(doc._id) === String(id)) return doc;
      }
      return null;
    };

    FriendConnection.deleteOne = async (query = {}) => {
      for (const [k, doc] of connections.entries()) {
        if (String(doc._id) === String(query._id)) {
          connections.delete(k);
          return { deletedCount: 1 };
        }
      }
      return { deletedCount: 0 };
    };

    FriendConnection.create = async (payload) => {
      const doc = {
        _id: `conn_${Date.now()}_${Math.random().toString(16).slice(2, 6)}`,
        ...payload,
        toObject() { return { ...this }; },
        async save() { connections.set(this.pairKey, this); return this; },
      };
      connections.set(doc.pairKey, doc);
      return doc;
    };

    ChatRoom.findOne = (query = {}) => {
      let found = null;
      for (const room of rooms.values()) {
        if (query.roomType && room.roomType !== query.roomType) continue;
        if (query.participantIds && query.participantIds.$all) {
          const allMatch = query.participantIds.$all.every((id) => room.participantIds.includes(id));
          if (!allMatch) continue;
          if (query.participantIds.$size && room.participantIds.length !== query.participantIds.$size) continue;
        }
        found = room;
        break;
      }
      return chainableLean(found);
    };

    ChatRoom.findById = async (id) => rooms.get(String(id)) || null;

    ChatRoom.create = async (payload) => {
      const doc = {
        _id: `room_${rooms.size + 1}`,
        status: 'ACTIVE',
        responderIds: [],
        ...payload,
        async save() { rooms.set(String(this._id), this); return this; },
      };
      rooms.set(String(doc._id), doc);
      return doc;
    };

    ChatRoom.updateMany = async (filter = {}, update = {}) => {
      let modifiedCount = 0;
      for (const room of rooms.values()) {
        if (filter.roomType && room.roomType !== filter.roomType) continue;
        if (filter.participantIds && filter.participantIds.$all) {
          const allMatch = filter.participantIds.$all.every((id) => room.participantIds.includes(id));
          if (!allMatch) continue;
        }
        if (update.$set) Object.assign(room, update.$set);
        modifiedCount += 1;
      }
      return { modifiedCount };
    };

    User.find = (query = {}) => {
      const results = [];
      for (const u of users.values()) {
        if (query._id && query._id.$in && !query._id.$in.includes(u._id)) continue;
        results.push(u);
      }
      return chainableLean(results);
    };

    User.findById = (id) => chainableLean(users.get(String(id)) || null);

    SafeMoment.findById = async (id) => moments.get(String(id)) || null;
  }

  function restoreStubs() {
    FriendConnection.findOne = origConnFindOne;
    FriendConnection.find = origConnFind;
    FriendConnection.findById = origConnFindById;
    FriendConnection.deleteOne = origConnDeleteOne;
    FriendConnection.create = origConnCreate;
    ChatRoom.findOne = origRoomFindOne;
    ChatRoom.findById = origRoomFindById;
    ChatRoom.create = origRoomCreate;
    ChatRoom.updateMany = origRoomUpdateMany;
    User.find = origUserFind;
    User.findById = origUserFindById;
    SafeMoment.findById = origMomentFindById;
  }

  installStubs();

  // Seed 3 users: Alice, Bob (accepted friend), Charlie (stranger), Dave (blocked)
  users.set('u_alice', { _id: 'u_alice', fullName: 'Nguyễn Alice', phoneNumber: '0901000001', safeId: 'SS-ALICE1', blockedHeroIds: [] });
  users.set('u_bob', { _id: 'u_bob', fullName: 'Trần Bob', phoneNumber: '0901000002', safeId: 'SS-BOB002', blockedHeroIds: [] });
  users.set('u_charlie', { _id: 'u_charlie', fullName: 'Lê Charlie', phoneNumber: '0901000003', safeId: 'SS-CHARL3', blockedHeroIds: [] });
  users.set('u_dave', { _id: 'u_dave', fullName: 'Phạm Dave', phoneNumber: '0901000004', safeId: 'SS-DAVE04', blockedHeroIds: [] });

  connections.set(makePairKey('u_alice', 'u_bob'), {
    _id: 'conn_ab',
    requesterId: 'u_alice',
    recipientId: 'u_bob',
    pairKey: makePairKey('u_alice', 'u_bob'),
    status: 'ACCEPTED',
    relationshipType: 'CLOSE_FRIEND',
  });
  connections.set(makePairKey('u_alice', 'u_dave'), {
    _id: 'conn_ad',
    requesterId: 'u_alice',
    recipientId: 'u_dave',
    pairKey: makePairKey('u_alice', 'u_dave'),
    status: 'BLOCKED',
    relationshipType: 'CLOSE_FRIEND',
  });

  try {
    await test('1. FriendService relationship states & assertAcceptedFriends enforce mutual friendship', async () => {
      assert.strictEqual((await friendService.getRelationshipState('u_alice', 'u_bob')).status, 'ACCEPTED');
      assert.strictEqual((await friendService.getRelationshipState('u_alice', 'u_charlie')).status, 'NONE');
      assert.strictEqual((await friendService.getRelationshipState('u_alice', 'u_dave')).status, 'BLOCKED');
      assert.strictEqual(await friendService.areAcceptedFriends('u_alice', 'u_bob'), true);
      assert.strictEqual(await friendService.areAcceptedFriends('u_alice', 'u_charlie'), false);

      await assert.rejects(
        () => friendService.assertAcceptedFriends('u_alice', 'u_charlie', 'nhắn tin trực tiếp'),
        (err) => err instanceof AppError && err.statusCode === 403 && err.details?.code === 'FRIENDSHIP_REQUIRED',
      );
      await assert.rejects(
        () => friendService.assertAcceptedFriends('u_alice', 'u_dave', 'nhắn tin trực tiếp'),
        (err) => err instanceof AppError && err.statusCode === 403 && err.details?.code === 'BLOCKED_BY_USER',
      );
    });

    await test('2. ChatService.getOrCreateDirectRoom blocks strangers/blocked users, allows friends & SOS bypass', async () => {
      // Stranger rejected
      await assert.rejects(
        () => chatService.getOrCreateDirectRoom('u_alice', 'u_charlie'),
        (err) => err.statusCode === 403 && err.details?.code === 'FRIENDSHIP_REQUIRED',
      );
      // Blocked rejected
      await assert.rejects(
        () => chatService.getOrCreateDirectRoom('u_alice', 'u_dave'),
        (err) => err.statusCode === 403 && err.details?.code === 'BLOCKED_BY_USER',
      );
      // Accepted friend succeeds
      const friendRoom = await chatService.getOrCreateDirectRoom('u_alice', 'u_bob');
      assert.ok(friendRoom && friendRoom.roomType === 'DIRECT' && friendRoom.status === 'ACTIVE');

      // System SOS bypass succeeds even without friendship (for emergency guardian SOS delivery)
      const sosRoom = await chatService.getOrCreateDirectRoom('u_alice', 'u_charlie', { systemSosBypass: true });
      assert.ok(sosRoom && sosRoom.roomType === 'DIRECT');
      // Reading existing SOS room with allowReadOnly=true works, but normal chat send (!allowReadOnly) is blocked
      await chatService.ensureRoomAccess('u_alice', sosRoom._id, { allowReadOnly: true });
      await assert.rejects(
        () => chatService.ensureRoomAccess('u_alice', sosRoom._id, { allowReadOnly: false }),
        (err) => err.statusCode === 403 && err.details?.code === 'FRIENDSHIP_REQUIRED',
      );
    });

    await test('3. ChatService.getChatContacts returns ONLY accepted friends (0 strangers)', async () => {
      const contacts = await chatService.getChatContacts('u_alice');
      const ids = contacts.map((c) => c.id);
      assert.deepStrictEqual(ids, ['u_bob'], `Expected only accepted friend u_bob, got: ${JSON.stringify(ids)}`);
    });

    await test('4. Unfriending locks DIRECT ChatRoom to READ_ONLY and emits friend:removed', async () => {
      const emitted = [];
      const fakeIo = {
        to(room) {
          return { emit(event, payload) { emitted.push({ room, event, payload }); } };
        },
      };
      const friendRoom = await chatService.getOrCreateDirectRoom('u_alice', 'u_bob');
      assert.strictEqual(friendRoom.status, 'ACTIVE');

      await friendService.removeConnection('u_alice', 'conn_ab', fakeIo);
      assert.strictEqual(friendRoom.status, 'READ_ONLY', 'DIRECT room must become READ_ONLY on unfriend');
      assert.ok(
        emitted.some((e) => e.event === 'friend:removed' && e.room === 'user:u_bob'),
        'Expected friend:removed event to peer',
      );
      await assert.rejects(
        () => chatService.ensureRoomAccess('u_alice', friendRoom._id, { allowReadOnly: false }),
        (err) => err.statusCode === 403,
      );

      // Re-friend Alice & Bob so subsequent call test has an accepted friend pair
      connections.set(makePairKey('u_alice', 'u_bob'), {
        _id: 'conn_ab_2',
        requesterId: 'u_alice',
        recipientId: 'u_bob',
        pairKey: makePairKey('u_alice', 'u_bob'),
        status: 'ACCEPTED',
        relationshipType: 'CLOSE_FRIEND',
      });
      const reopened = await chatService.getOrCreateDirectRoom('u_alice', 'u_bob');
      assert.strictEqual(reopened.status, 'ACTIVE', 'Re-friending should reactivate READ_ONLY DIRECT room');
    });

    await test('5. momentController.replyMoment returns 403 FRIENDSHIP_REQUIRED for non-friends', async () => {
      moments.set('m_charlie', {
        _id: 'm_charlie',
        userId: 'u_charlie',
        replies: [],
        async save() { return this; },
      });
      let statusCode = 200;
      let jsonBody = null;
      const req = {
        params: { id: 'm_charlie' },
        body: { userId: 'u_alice', message: 'Xin chào người lạ' },
        headers: {},
        app: { get: () => null },
      };
      const res = {
        status(code) { statusCode = code; return this; },
        json(body) { jsonBody = body; return this; },
      };
      await momentController.replyMoment(req, res);
      assert.strictEqual(statusCode, 403);
      assert.strictEqual(jsonBody?.code, 'FRIENDSHIP_REQUIRED');
    });

    await test('6. Socket.IO call:invite enforces auth + mutual friendship + block guard', async () => {
      const httpServer = http.createServer();
      const io = initializeSocket(httpServer);
      const roomEmits = [];
      const origTo = io.to.bind(io);
      io.to = (room) => {
        const target = origTo(room);
        return {
          emit(event, payload) {
            roomEmits.push({ room, event, payload });
            return target.emit(event, payload);
          },
        };
      };

      const connectionListeners = io.sockets.listeners('connection');
      assert.ok(connectionListeners.length > 0, 'initializeSocket must register connection handler');

      function createMockSocket(userId) {
        const sock = new EventEmitter();
        sock.id = `sock_${userId || 'anon'}_${Math.random().toString(16).slice(2, 6)}`;
        sock.userId = userId;
        sock.handshake = { auth: {}, query: {} };
        sock.emitted = [];
        sock.emit = (ev, data) => {
          sock.emitted.push({ ev, data });
          return true;
        };
        sock.join = () => {};
        sock.leave = () => {};
        sock.to = () => ({ emit() {} });
        for (const fn of connectionListeners) {
          fn(sock);
        }
        sock.trigger = async (ev, payload) => {
          const listeners = sock.listeners(ev);
          for (const fn of listeners) {
            await fn(payload);
          }
        };
        return sock;
      }

      try {
        // 6a. Unauthenticated socket trying to spoof callerId -> UNAUTHORIZED
        const anonSock = createMockSocket('');
        await anonSock.trigger('call:invite', { callerId: 'u_alice', calleeId: 'u_bob', callType: 'VOICE' });
        const anonRej = anonSock.emitted.find((e) => e.ev === 'call:rejected');
        assert.ok(anonRej && anonRej.data.reason === 'UNAUTHORIZED', `Expected UNAUTHORIZED, got ${JSON.stringify(anonRej)}`);

        // 6b. Authenticated Alice calling stranger Charlie -> FRIENDSHIP_REQUIRED
        const aliceSock = createMockSocket('u_alice');
        await aliceSock.trigger('call:invite', { calleeId: 'u_charlie', callType: 'VOICE', callerName: 'Alice' });
        const strangerRej = aliceSock.emitted.find((e) => e.ev === 'call:rejected');
        assert.ok(
          strangerRej && strangerRej.data.reason === 'FRIENDSHIP_REQUIRED',
          `Expected FRIENDSHIP_REQUIRED, got ${JSON.stringify(strangerRej)}`,
        );
        assert.strictEqual(
          roomEmits.some((e) => e.room === 'user:u_charlie' && e.event === 'call:incoming'),
          false,
          'Stranger must NEVER receive call:incoming',
        );

        // 6c. Authenticated Alice calling blocked Dave -> BLOCKED_BY_USER
        aliceSock.emitted = [];
        await aliceSock.trigger('call:invite', { calleeId: 'u_dave', callType: 'VIDEO', callerName: 'Alice' });
        const blockedRej = aliceSock.emitted.find((e) => e.ev === 'call:rejected');
        assert.ok(
          blockedRej && blockedRej.data.reason === 'BLOCKED_BY_USER',
          `Expected BLOCKED_BY_USER, got ${JSON.stringify(blockedRej)}`,
        );

        // 6d. Authenticated Alice calling accepted friend Bob -> call:incoming delivered!
        aliceSock.emitted = [];
        roomEmits.length = 0;
        await aliceSock.trigger('call:invite', { calleeId: 'u_bob', callType: 'VOICE', callerName: 'Alice' });
        assert.ok(
          roomEmits.some((e) => e.room === 'user:u_bob' && e.event === 'call:incoming'),
          'Accepted friend Bob must receive call:incoming',
        );
      } finally {
        io.close();
      }
    });

    await test('7. errorHandler surfaces structured AppError details.code (FRIENDSHIP_REQUIRED)', async () => {
      let statusCode = 500;
      let payload = null;
      const err = new AppError('Cần kết bạn', 403, { code: 'FRIENDSHIP_REQUIRED', relationStatus: 'NONE' });
      errorHandler(err, {}, {
        status(c) { statusCode = c; return this; },
        json(b) { payload = b; return this; },
      }, () => {});
      assert.strictEqual(statusCode, 403);
      assert.strictEqual(payload?.code, 'FRIENDSHIP_REQUIRED');
      assert.strictEqual(payload?.details?.relationStatus, 'NONE');
    });

    await test('8. SoloCare AI Clinical Voice metadata (voiceProfile, clinicalDomain, spokenScript, contraindications, protocolReference)', async () => {
      const oldKey = process.env.GEMINI_API_KEY;
      process.env.GEMINI_API_KEY = '';
      try {
        // 8a. Schema accepts all 5 new Nhóm 44 fields
        const doc = new SoloCareChatLog({
          userId: 'u_alice',
          role: 'assistant',
          mode: 'COMPANION',
          content: 'Khẩn cấp nghi đột quỵ BE-FAST',
          triageLevel: 'RED_CALL_115_NOW',
          voiceProfile: 'EMERGENCY_CPR',
          clinicalDomain: 'STROKE_BEFAST',
          spokenScript: 'Cảnh báo khẩn cấp. Gọi một một năm ngay lập tức.',
          contraindications: ['KHÔNG cho uống nước hay thuốc hạ áp'],
          protocolReference: 'AHA/ASA Stroke BE-FAST 2024',
        });
        await doc.validate();

        // 8b. Stroke BE-FAST -> EMERGENCY_CPR
        const stroke = await soloCareAiService.chat('u_alice', {
          message: 'Bố mình đột nhiên méo miệng, nói ngọng và yếu nửa người phải!',
          mode: 'COMPANION',
        });
        assert.strictEqual(stroke.voiceProfile, 'EMERGENCY_CPR');
        assert.strictEqual(stroke.clinicalDomain, 'STROKE_BEFAST');
        assert.ok(stroke.spokenScript && stroke.spokenScript.length > 20, 'spokenScript must be populated');
        assert.ok(Array.isArray(stroke.contraindications) && stroke.contraindications.length > 0);
        assert.ok(stroke.protocolReference.includes('BE-FAST'));

        // 8c. Burn First Aid -> CLINICAL_FIRST_AID
        const burn = await soloCareAiService.chat('u_alice', {
          message: 'Mình vừa bị bỏng nước sôi ở mu bàn tay, phồng rộp nhẹ, xử trí thế nào?',
          mode: 'WOUND',
        });
        assert.strictEqual(burn.voiceProfile, 'CLINICAL_FIRST_AID');
        assert.strictEqual(burn.clinicalDomain, 'BURN_CARE');
        assert.ok(
          burn.contraindications.some((c) => c.toLowerCase().includes('kem đánh răng') || c.toLowerCase().includes('nước đá')),
          `Burn contraindications must warn against ice/toothpaste: ${JSON.stringify(burn.contraindications)}`,
        );

        // 8d. DrugShield Medication -> MEDICATION_PHARMACIST
        const med = await soloCareAiService.chat('u_alice', {
          message: 'Mình bị sốt xuất huyết có uống Ibuprofen được không?',
          mode: 'MEDICATION',
        });
        assert.strictEqual(med.voiceProfile, 'MEDICATION_PHARMACIST');
        assert.strictEqual(med.clinicalDomain, 'MEDICATION_SAFETY');
        assert.ok(med.allergyWarning.length > 0);
        assert.ok(med.contraindications.length > 0);

        // 8e. Panic Attack -> CALM_REASSURANCE
        const panic = await soloCareAiService.chat('u_alice', {
          message: 'Mình đang hoảng loạn tim đập nhanh và run quá, giúp mình bình tĩnh lại',
          mode: 'COMPANION',
        });
        assert.strictEqual(panic.voiceProfile, 'CALM_REASSURANCE');
        assert.strictEqual(panic.clinicalDomain, 'PANIC_BREATHING');
        assert.strictEqual(panic.suggestBreathing, true);

        // 8f. Stalking / Security -> STEALTH_SAFETY
        const stealth = await soloCareAiService.chat('u_alice', {
          message: 'Có người lạ đang bám đuôi đi theo mình ngoài hẻm vắng lúc khuya',
          mode: 'COMPANION',
        });
        assert.strictEqual(stealth.voiceProfile, 'STEALTH_SAFETY');
        assert.strictEqual(stealth.clinicalDomain, 'PERSONAL_SECURITY');
      } finally {
        process.env.GEMINI_API_KEY = oldKey;
      }
    });

    console.log(`\nALL ${passed} NHÓM 44 BACKEND TESTS PASSED!`);
  } finally {
    restoreStubs();
  }
}

runTests()
  .then(() => process.exit(0))
  .catch((err) => {
    console.error('NHÓM 44 BACKEND TEST FAILED:', err);
    process.exit(1);
  });
