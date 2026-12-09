/* eslint-disable no-console */
const { test } = require('node:test');
const assert = require('node:assert/strict');
const EventEmitter = require('events');
const http = require('http');

const FriendConnection = require('../src/models/FriendConnection');
const ChatRoom = require('../src/models/ChatRoom');
const Message = require('../src/models/Message');
const RescueIncident = require('../src/models/RescueIncident');
const EmergencyLog = require('../src/models/EmergencyLog');
const User = require('../src/models/User');

const friendService = require('../src/services/friendService');
const chatService = require('../src/services/chatService');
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

function makePairKey(a, b) {
  return [String(a).trim(), String(b).trim()].sort().join('::');
}

function createHarness() {
  const users = new Map();
  const connections = new Map();
  const rooms = new Map();

  const orig = {
    connFindOne: FriendConnection.findOne,
    connFind: FriendConnection.find,
    roomFindOne: ChatRoom.findOne,
    roomFind: ChatRoom.find,
    roomFindById: ChatRoom.findById,
    roomCreate: ChatRoom.create,
    userFind: User.find,
    userFindOne: User.findOne,
    userFindById: User.findById,
    msgFindOne: Message.findOne,
    msgCountDocuments: Message.countDocuments,
    msgAggregate: Message.aggregate,
    incidentFind: RescueIncident.find,
    logFind: EmergencyLog.find,
  };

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
    const out = [];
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
      out.push(doc);
    }
    return chainableLean(out);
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

  ChatRoom.find = (query = {}) => {
    const out = [];
    for (const room of rooms.values()) {
      if (query.roomType) {
        if (typeof query.roomType === 'string' && room.roomType !== query.roomType) continue;
        if (query.roomType.$in && !query.roomType.$in.includes(room.roomType)) continue;
      }
      if (query.participantIds) {
        if (typeof query.participantIds === 'string' && !room.participantIds.includes(query.participantIds)) continue;
        if (query.participantIds.$in && !query.participantIds.$in.some((id) => room.participantIds.includes(id))) continue;
      }
      out.push(room);
    }
    return chainableLean(out);
  };

  ChatRoom.findById = async (id) => rooms.get(String(id)) || null;

  ChatRoom.create = async (payload) => {
    const doc = {
      _id: `room_${rooms.size + 1}`,
      status: 'ACTIVE',
      responderIds: [],
      createdAt: new Date(),
      updatedAt: new Date(),
      ...payload,
      async save() {
        rooms.set(String(this._id), this);
        return this;
      },
    };
    rooms.set(String(doc._id), doc);
    return doc;
  };

  User.find = (query = {}) => {
    const out = [];
    for (const u of users.values()) {
      if (query._id) {
        if (query._id.$in && !query._id.$in.includes(u._id)) continue;
        if (query._id.$ne && u._id === query._id.$ne) continue;
      }
      if (query.isActive && query.isActive.$ne === false && u.isActive === false) continue;
      if (query.role) {
        if (typeof query.role === 'string' && u.role !== query.role) continue;
        if (query.role.$in && !query.role.$in.includes(u.role)) continue;
      }
      out.push(u);
    }
    return chainableLean(out);
  };

  User.findOne = (query = {}) => {
    let found = null;
    for (const u of users.values()) {
      if (query.email) {
        if (query.email instanceof RegExp) {
          if (query.email.test(String(u.email || ''))) { found = u; break; }
        } else if (String(u.email || '').toLowerCase() === String(query.email).toLowerCase()) {
          found = u; break;
        }
      } else if (query.safeId && u.safeId === query.safeId) {
        found = u; break;
      }
    }
    return chainableLean(found);
  };

  User.findById = (id) => chainableLean(users.get(String(id)) || null);
  Message.findOne = () => chainableLean(null);
  Message.countDocuments = async () => 0;
  Message.aggregate = async () => [];
  RescueIncident.find = () => chainableLean([]);
  EmergencyLog.find = () => chainableLean([]);

  // Seed accounts
  users.set('u_admin', {
    _id: 'u_admin',
    fullName: 'SafeSolo companyVN',
    email: 'safesolocompanyvn@gmail.com',
    phoneNumber: '0917747837',
    safeId: 'SS-ADM001',
    role: 'admin',
    isActive: true,
    blockedHeroIds: [],
    async save() { return this; },
  });
  users.set('u_inactive_admin', {
    _id: 'u_inactive_admin',
    fullName: 'Suspended Admin',
    email: 'oldadmin@safesolo.vn',
    safeId: 'SS-ADM002',
    role: 'admin',
    isActive: false,
    blockedHeroIds: [],
    async save() { return this; },
  });
  users.set('u_hero', {
    _id: 'u_hero',
    fullName: 'minhquandoan66 User',
    email: 'minhquandoan66@gmail.com',
    phoneNumber: '0909000066',
    safeId: 'SS-FBJ2WD',
    role: 'hero',
    isHero: true,
    isActive: true,
    blockedHeroIds: [],
    async save() { return this; },
  });
  users.set('u_stranger', {
    _id: 'u_stranger',
    fullName: 'Người Lạ',
    email: 'stranger@example.com',
    phoneNumber: '0909000099',
    safeId: 'SS-STR099',
    role: 'user',
    isActive: true,
    blockedHeroIds: [],
    async save() { return this; },
  });
  users.set('u_blocked', {
    _id: 'u_blocked',
    fullName: 'Blocked User',
    email: 'blocked@example.com',
    safeId: 'SS-BLK001',
    role: 'user',
    isActive: true,
    blockedHeroIds: [],
    async save() { return this; },
  });

  connections.set(makePairKey('u_admin', 'u_blocked'), {
    _id: 'conn_admin_blocked',
    requesterId: 'u_blocked',
    recipientId: 'u_admin',
    pairKey: makePairKey('u_admin', 'u_blocked'),
    status: 'BLOCKED',
    relationshipType: 'CLOSE_FRIEND',
  });

  function restore() {
    FriendConnection.findOne = orig.connFindOne;
    FriendConnection.find = orig.connFind;
    ChatRoom.findOne = orig.roomFindOne;
    ChatRoom.find = orig.roomFind;
    ChatRoom.findById = orig.roomFindById;
    ChatRoom.create = orig.roomCreate;
    User.find = orig.userFind;
    User.findOne = orig.userFindOne;
    User.findById = orig.userFindById;
    Message.findOne = orig.msgFindOne;
    Message.countDocuments = orig.msgCountDocuments;
    Message.aggregate = orig.msgAggregate;
    RescueIncident.find = orig.incidentFind;
    EmergencyLog.find = orig.logFind;
  }

  return { users, connections, rooms, restore };
}

test('Nhóm 68.1: friendService allows active Admin <-> User without friendship, blocks normal strangers, inactive admin, and BLOCKED pairs', async () => {
  const h = createHarness();
  try {
    // Active Admin -> Hero (no FriendConnection)
    const adminToHero = await friendService.canDirectCommunicate('u_admin', 'u_hero');
    assert.equal(adminToHero.allowed, true);
    assert.equal(adminToHero.status, 'ADMIN_DIRECT');
    assert.equal(adminToHero.isAdminDirect, true);

    const assertAtoH = await friendService.assertAcceptedFriends('u_admin', 'u_hero', 'nhắn tin trực tiếp');
    assert.equal(assertAtoH.status, 'ADMIN_DIRECT');
    assert.equal(assertAtoH.isAdminDirect, true);

    // Hero -> Active Admin (can reply/call back without friendship)
    const heroToAdmin = await friendService.canDirectCommunicate('u_hero', 'u_admin');
    assert.equal(heroToAdmin.allowed, true);
    assert.equal(heroToAdmin.status, 'ADMIN_DIRECT');
    assert.equal(heroToAdmin.isAdminDirect, true);

    // Normal Hero <-> Stranger still strictly blocked
    const heroToStranger = await friendService.canDirectCommunicate('u_hero', 'u_stranger');
    assert.equal(heroToStranger.allowed, false);
    assert.equal(heroToStranger.status, 'NONE');
    await assert.rejects(
      () => friendService.assertAcceptedFriends('u_hero', 'u_stranger', 'nhắn tin trực tiếp'),
      (err) => err instanceof AppError && err.statusCode === 403 && err.details?.code === 'FRIENDSHIP_REQUIRED',
    );

    // Inactive admin cannot bypass
    const inactiveToHero = await friendService.canDirectCommunicate('u_inactive_admin', 'u_hero');
    assert.equal(inactiveToHero.allowed, false);

    // BLOCKED pair still blocked even with Admin
    const adminToBlocked = await friendService.canDirectCommunicate('u_admin', 'u_blocked');
    assert.equal(adminToBlocked.allowed, false);
    assert.equal(adminToBlocked.status, 'BLOCKED');
    await assert.rejects(
      () => friendService.assertAcceptedFriends('u_admin', 'u_blocked', 'nhắn tin trực tiếp'),
      (err) => err instanceof AppError && err.statusCode === 403 && err.details?.code === 'BLOCKED_BY_USER',
    );
  } finally {
    h.restore();
  }
});

test('Nhóm 68.2: chatService getOrCreateDirectRoom, ensureRoomAccess, getInbox & getChatContacts unlock Admin direct channel', async () => {
  const h = createHarness();
  try {
    // Admin creates DIRECT room with non-friend Hero
    const room = await chatService.getOrCreateDirectRoom('u_admin', 'u_hero');
    assert.equal(room.roomType, 'DIRECT');
    assert.equal(room.status, 'ACTIVE');

    // Both Admin and Hero pass ensureRoomAccess without friendship
    await chatService.ensureRoomAccess('u_admin', room._id, { allowReadOnly: false });
    await chatService.ensureRoomAccess('u_hero', room._id, { allowReadOnly: false });

    // Inbox for BOTH accounts marks isAdminDirect=true, canMessage=true, canCall=true,
    // and Nhóm 73 categorizes non-friend Admin-Direct rooms as UNFRIENDED (isMutualFriend=false)
    const adminInbox = await chatService.getInbox('u_admin', null);
    assert.equal(adminInbox.length, 1);
    assert.equal(adminInbox[0].isAdminDirect, true);
    assert.equal(adminInbox[0].isMutualFriend, false);
    assert.equal(adminInbox[0].isUnfriendedDirect, true);
    assert.equal(adminInbox[0].chatCategory, 'UNFRIENDED');
    assert.equal(adminInbox[0].canDirectCommunicate, true);
    assert.equal(adminInbox[0].canMessage, true);
    assert.equal(adminInbox[0].canCall, true);
    assert.equal(adminInbox[0].relationStatus, 'ADMIN_DIRECT');

    const heroInbox = await chatService.getInbox('u_hero', null);
    assert.equal(heroInbox.length, 1);
    assert.equal(heroInbox[0].isAdminDirect, true);
    assert.equal(heroInbox[0].isMutualFriend, false);
    assert.equal(heroInbox[0].chatCategory, 'UNFRIENDED');
    assert.equal(heroInbox[0].canDirectCommunicate, true);
    assert.equal(heroInbox[0].canMessage, true);
    assert.equal(heroInbox[0].canCall, true);

    // Nhóm 73: Default getChatContacts returns ONLY accepted 2-way friends (zero strangers/non-friends)
    assert.deepEqual(await chatService.getChatContacts('u_admin', null), []);
    assert.deepEqual(await chatService.getChatContacts('u_hero', null), []);

    // Explicit includeAdminDirectory=true still unlocks Admin directory & Admin support lookup
    const adminContacts = await chatService.getChatContacts('u_admin', null, { includeAdminDirectory: true });
    const adminContactIds = adminContacts.map((c) => c.id);
    assert.ok(adminContactIds.includes('u_hero'));
    assert.ok(adminContactIds.includes('u_stranger'));
    assert.ok(!adminContactIds.includes('u_blocked'));
    assert.ok(!adminContactIds.includes('u_inactive_admin'));
    const heroEntry = adminContacts.find((c) => c.id === 'u_hero');
    assert.equal(heroEntry.isAdminDirect, true);
    assert.equal(heroEntry.canCall, true);
    assert.equal(heroEntry.relationshipType, 'HERO_OPS');

    // Contacts for Hero with includeAdminDirectory=true includes active Admin ONLY (not u_stranger!)
    const heroContacts = await chatService.getChatContacts('u_hero', null, { includeAdminDirectory: true });
    const heroContactIds = heroContacts.map((c) => c.id);
    assert.deepEqual(heroContactIds, ['u_admin']);
    assert.equal(heroContacts[0].isAdminDirect, true);
    assert.equal(heroContacts[0].relationshipType, 'ADMIN_SUPPORT');
  } finally {
    h.restore();
  }
});

test('Nhóm 68.3: socketServer call:invite allows Admin -> Hero & Hero -> Admin calls, rejects Stranger -> Hero', async () => {
  const h = createHarness();
  const fakeHttpServer = http.createServer();
  const io = initializeSocket(fakeHttpServer);
  const roomEmits = [];
  const origTo = io.to.bind(io);
  function wrapRoomEmitter(roomsList, target) {
    return {
      to(nextRoom) {
        const nextTarget = typeof target.to === 'function' ? target.to(nextRoom) : target;
        return wrapRoomEmitter([...roomsList, nextRoom], nextTarget);
      },
      emit(event, payload) {
        for (const r of roomsList) {
          roomEmits.push({ room: r, event, payload });
        }
        return target.emit(event, payload);
      },
    };
  }
  io.to = (room) => wrapRoomEmitter([room], origTo(room));

  const connectionListeners = io.sockets.listeners('connection');

  function createMockSocket(userId) {
    const sock = new EventEmitter();
    sock.id = `sock_${userId}_${Math.random().toString(16).slice(2, 6)}`;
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
    // Admin calls non-friend Hero -> call:incoming delivered!
    const adminSock = createMockSocket('u_admin');
    await adminSock.trigger('call:invite', {
      callId: 'call-admin-hero-1',
      calleeId: 'u_hero',
      callType: 'VOICE',
      callerName: 'SafeSolo companyVN',
    });
    assert.equal(adminSock.emitted.some((e) => e.ev === 'call:rejected'), false);
    assert.ok(
      roomEmits.some((e) => e.room === 'user:u_hero' && e.event === 'call:incoming'),
      'Hero must receive call:incoming from Admin without friendship',
    );
    // Clean up active call so callee is not busy
    await adminSock.trigger('call:end', { callId: 'call-admin-hero-1' });

    // Hero calls Admin back -> call:incoming delivered!
    roomEmits.length = 0;
    const heroSock = createMockSocket('u_hero');
    await heroSock.trigger('call:invite', {
      callId: 'call-hero-admin-1',
      calleeId: 'u_admin',
      callType: 'VIDEO',
      callerName: 'minhquandoan66 User',
    });
    assert.equal(heroSock.emitted.some((e) => e.ev === 'call:rejected'), false);
    assert.ok(
      roomEmits.some((e) => e.room === 'user:u_admin' && e.event === 'call:incoming'),
      'Admin must receive call:incoming from Hero without friendship',
    );
    await heroSock.trigger('call:end', { callId: 'call-hero-admin-1' });

    // Stranger calls Hero -> STILL rejected with FRIENDSHIP_REQUIRED
    roomEmits.length = 0;
    const strangerSock = createMockSocket('u_stranger');
    await strangerSock.trigger('call:invite', {
      callId: 'call-stranger-hero-1',
      calleeId: 'u_hero',
      callType: 'VOICE',
      callerName: 'Người Lạ',
    });
    const rej = strangerSock.emitted.find((e) => e.ev === 'call:rejected');
    assert.ok(rej && rej.data.reason === 'FRIENDSHIP_REQUIRED');
    assert.equal(
      roomEmits.some((e) => e.room === 'user:u_hero' && e.event === 'call:incoming'),
      false,
    );
  } finally {
    io.close();
    fakeHttpServer.close();
    h.restore();
  }
});

test('Nhóm 68.4: friendService.lookupUser supports Email lookup and flags isAdminDirect & canDirectCommunicate', async () => {
  const h = createHarness();
  try {
    const res = await friendService.lookupUser('u_admin', 'minhquandoan66@gmail.com', null);
    assert.equal(res.user.id, 'u_hero');
    assert.equal(res.user.email, 'minhquandoan66@gmail.com');
    assert.equal(res.relationStatus, 'NONE');
    assert.equal(res.isAdminDirect, true);
    assert.equal(res.canDirectCommunicate, true);

    const normalRes = await friendService.lookupUser('u_stranger', 'minhquandoan66@gmail.com', null);
    assert.equal(normalRes.user.id, 'u_hero');
    assert.equal(normalRes.isAdminDirect, false);
    assert.equal(normalRes.canDirectCommunicate, false);
  } finally {
    h.restore();
  }
});
