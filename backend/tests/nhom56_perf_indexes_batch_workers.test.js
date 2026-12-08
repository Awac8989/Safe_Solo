const { describe, test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const Message = require('../src/models/Message');
const ChatRoom = require('../src/models/ChatRoom');
const FriendConnection = require('../src/models/FriendConnection');
const RescueIncident = require('../src/models/RescueIncident');
const User = require('../src/models/User');

const chatService = require('../src/services/chatService');
const hospitalDispatchService = require('../src/services/hospitalDispatchService');
const HospitalTraumaCenter = require('../src/models/HospitalTraumaCenter');
const authService = require('../src/services/authService');
const deadmanWorker = require('../src/workers/deadmanWorker');
const dispatchWorker = require('../src/workers/dispatchWorker');

function hasCompoundIndex(schema, expectedSpec) {
  const indexes = schema.indexes();
  const targetJson = JSON.stringify(expectedSpec);
  return indexes.some(([spec]) => JSON.stringify(spec) === targetJson);
}

function chainableLean(result) {
  return {
    sort() { return this; },
    select() { return this; },
    limit() { return this; },
    lean: async () => result,
  };
}

describe('Nhóm 56 (Gói B): Perf indexes, batched inbox, Redis locks, caching & resilience', () => {
  test('1. Compound indexes are registered on Message, ChatRoom, FriendConnection, RescueIncident, User', () => {
    assert.equal(hasCompoundIndex(Message.schema, { roomId: 1, createdAt: -1 }), true);
    assert.equal(hasCompoundIndex(Message.schema, { roomId: 1, senderId: 1, createdAt: -1 }), true);
    assert.equal(hasCompoundIndex(ChatRoom.schema, { participantIds: 1, roomType: 1, updatedAt: -1 }), true);
    assert.equal(hasCompoundIndex(FriendConnection.schema, { requesterId: 1, status: 1 }), true);
    assert.equal(hasCompoundIndex(FriendConnection.schema, { recipientId: 1, status: 1 }), true);
    assert.equal(hasCompoundIndex(RescueIncident.schema, { status: 1, createdAt: -1 }), true);
    assert.equal(hasCompoundIndex(RescueIncident.schema, { victimId: 1, status: 1 }), true);
    assert.equal(hasCompoundIndex(User.schema, { blockedHeroIds: 1 }), true);
  });

  test('2. chatService.getInbox batches last-message & unread counts in 2 aggregate calls (0 N+1 findOne/countDocuments)', async () => {
    const origChatFind = ChatRoom.find;
    const origFriendFind = FriendConnection.find;
    const origUserFind = User.find;
    const origMsgAgg = Message.aggregate;
    const origMsgFindOne = Message.findOne;
    const origMsgCount = Message.countDocuments;
    const origGetAccessible = chatService.getAccessibleIncidentUserIds;

    let aggCalls = 0;
    let findOneCalls = 0;
    let countDocCalls = 0;

    try {
      const now = new Date();
      const rooms = [
        { _id: 'room-a', roomType: 'DIRECT', participantIds: ['u-me', 'u-1'], status: 'ACTIVE', updatedAt: now },
        { _id: 'room-b', roomType: 'DIRECT', participantIds: ['u-me', 'u-2'], status: 'ACTIVE', updatedAt: now },
        { _id: 'room-c', roomType: 'GROUP', title: 'Gia đình', participantIds: ['u-me', 'u-1', 'u-2'], status: 'ACTIVE', updatedAt: now },
      ];

      ChatRoom.find = (filter) => {
        if (filter?.roomType === 'INCIDENT') return chainableLean([]);
        return chainableLean(rooms);
      };
      FriendConnection.find = () => chainableLean([
        { _id: 'fc-1', requesterId: 'u-me', recipientId: 'u-1', status: 'ACCEPTED', relationshipType: 'GUARDIAN_SOS' },
        { _id: 'fc-2', requesterId: 'u-2', recipientId: 'u-me', status: 'ACCEPTED', relationshipType: 'CLOSE_FRIEND' },
      ]);
      User.find = () => chainableLean([
        { _id: 'u-me', fullName: 'Me', safeId: 'SS-ME' },
        { _id: 'u-1', fullName: 'Peer 1', safeId: 'SS-1' },
        { _id: 'u-2', fullName: 'Peer 2', safeId: 'SS-2' },
      ]);
      chatService.getAccessibleIncidentUserIds = async () => null;

      Message.findOne = () => {
        findOneCalls++;
        throw new Error('Should not run N+1 Message.findOne when batch aggregate succeeds');
      };
      Message.countDocuments = async () => {
        countDocCalls++;
        throw new Error('Should not run N+1 Message.countDocuments when batch aggregate succeeds');
      };
      Message.aggregate = async (pipeline) => {
        aggCalls++;
        const groupStage = pipeline.find((s) => s.$group)?.$group || {};
        if (groupStage.lastMsg) {
          return [
            { _id: 'room-a', lastMsg: { _id: 'm1', roomId: 'room-a', messageType: 'TEXT', content: 'Hello A', createdAt: now } },
            { _id: 'room-b', lastMsg: { _id: 'm2', roomId: 'room-b', messageType: 'TEXT', content: 'Hello B', createdAt: now } },
          ];
        }
        return [
          { _id: 'room-a', count: 3 },
          { _id: 'room-c', count: 5 },
        ];
      };

      const inbox = await chatService.getInbox('u-me', null);
      assert.equal(inbox.length, 3);
      assert.equal(aggCalls, 2);
      assert.equal(findOneCalls, 0);
      assert.equal(countDocCalls, 0);

      const roomA = inbox.find((r) => r.id === 'room-a');
      const roomB = inbox.find((r) => r.id === 'room-b');
      const roomC = inbox.find((r) => r.id === 'room-c');
      assert.equal(roomA.unreadCount, 3);
      assert.equal(roomA.lastMessagePreview, 'Hello A');
      assert.equal(roomB.unreadCount, 0);
      assert.equal(roomC.unreadCount, 5);
    } finally {
      ChatRoom.find = origChatFind;
      FriendConnection.find = origFriendFind;
      User.find = origUserFind;
      Message.aggregate = origMsgAgg;
      Message.findOne = origMsgFindOne;
      Message.countDocuments = origMsgCount;
      chatService.getAccessibleIncidentUserIds = origGetAccessible;
    }
  });

  test('3. deadmanWorker & dispatchWorker distributed Redis NX PX locks serialize concurrent runs', async () => {
    const store = new Map();
    const fakeRedis = {
      async set(key, val, nx, px, ttl) {
        assert.equal(nx, 'NX');
        assert.equal(px, 'PX');
        assert.ok(ttl > 0);
        if (store.has(key)) return null;
        store.set(key, val);
        return 'OK';
      },
      async del(key) {
        store.delete(key);
        return 1;
      },
    };

    assert.equal(await deadmanWorker.acquireLock('k:deadman', 20000, fakeRedis), true);
    assert.equal(await deadmanWorker.acquireLock('k:deadman', 20000, fakeRedis), false);
    await deadmanWorker.releaseLock('k:deadman', fakeRedis);
    assert.equal(await deadmanWorker.acquireLock('k:deadman', 20000, fakeRedis), true);
    await deadmanWorker.releaseLock('k:deadman', fakeRedis);

    assert.equal(await dispatchWorker.acquireLock('k:dispatch', 12000, fakeRedis), true);
    assert.equal(await dispatchWorker.acquireLock('k:dispatch', 12000, fakeRedis), false);
    await dispatchWorker.releaseLock('k:dispatch', fakeRedis);
    assert.equal(await dispatchWorker.acquireLock('k:dispatch', 12000, fakeRedis), true);
    await dispatchWorker.releaseLock('k:dispatch', fakeRedis);
  });

  test('4. hospitalDispatchService caches hospital list and invalidates on demand', async () => {
    hospitalDispatchService.invalidateHospitalCache();
    assert.equal(hospitalDispatchService._hospitalCache, null);
    assert.equal(hospitalDispatchService._hospitalCacheExpiresAt, 0);

    // Seed cache directly and verify TTL hit + invalidation
    hospitalDispatchService._hospitalCache = [{ hospitalCode: 'BV_TEST' }];
    hospitalDispatchService._hospitalCacheExpiresAt = Date.now() + 60_000;
    const cached = await hospitalDispatchService._getAllHospitalsCached();
    assert.equal(cached.length, 1);
    assert.equal(cached[0].hospitalCode, 'BV_TEST');

    hospitalDispatchService.invalidateHospitalCache();
    assert.equal(hospitalDispatchService._hospitalCache, null);

    // Also verify mocked find bypasses stale cache
    const origFind = HospitalTraumaCenter.find;
    try {
      HospitalTraumaCenter.find = () => ({ lean: async () => [{ hospitalCode: 'BV_MOCKED' }] });
      const fresh = await hospitalDispatchService._getAllHospitalsCached();
      assert.equal(fresh[0].hospitalCode, 'BV_MOCKED');
    } finally {
      HospitalTraumaCenter.find = origFind;
      hospitalDispatchService.invalidateHospitalCache();
    }
  });

  test('5. authService.googleAuth passes AbortSignal timeout to fetch', async () => {
    const origFetch = global.fetch;
    let receivedSignal = null;
    try {
      global.fetch = async (_url, opts) => {
        receivedSignal = opts?.signal || null;
        return { ok: false, status: 401, json: async () => ({}) };
      };
      await assert.rejects(
        () => authService.googleAuth({ idToken: 'fake-token-for-timeout-check' }),
        /không hợp lệ/i,
      );
      assert.ok(receivedSignal, 'Expected AbortSignal passed to fetch');
    } finally {
      global.fetch = origFetch;
    }
  });

  test('6. database.js pool options & redis.js exponential backoff are configured', () => {
    const dbSrc = fs.readFileSync(path.join(__dirname, '../src/config/database.js'), 'utf8');
    assert.match(dbSrc, /maxPoolSize:\s*20/);
    assert.match(dbSrc, /minPoolSize:\s*2/);
    assert.match(dbSrc, /serverSelectionTimeoutMS:\s*5000/);
    assert.match(dbSrc, /socketTimeoutMS:\s*45000/);

    const redisSrc = fs.readFileSync(path.join(__dirname, '../src/config/redis.js'), 'utf8');
    assert.match(redisSrc, /Math\.min\(30000/);
    assert.match(redisSrc, /Math\.pow\(2/);
    assert.match(redisSrc, /on\('ready'/);
  });
});
