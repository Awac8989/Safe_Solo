/* eslint-disable no-console */
const { test } = require('node:test');
const assert = require('node:assert/strict');

const FriendConnection = require('../src/models/FriendConnection');
const ChatRoom = require('../src/models/ChatRoom');
const Message = require('../src/models/Message');
const RescueIncident = require('../src/models/RescueIncident');
const EmergencyLog = require('../src/models/EmergencyLog');
const User = require('../src/models/User');

const chatService = require('../src/services/chatService');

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

function createHarness() {
  const users = new Map();
  const connections = [];
  const rooms = [];

  const orig = {
    connFind: FriendConnection.find,
    roomFind: ChatRoom.find,
    userFind: User.find,
    userFindById: User.findById,
    msgFindOne: Message.findOne,
    msgCountDocuments: Message.countDocuments,
    msgAggregate: Message.aggregate,
    incidentFind: RescueIncident.find,
    logFind: EmergencyLog.find,
  };

  FriendConnection.find = (query = {}) => {
    const out = connections.filter((doc) => {
      if (query.status && doc.status !== query.status) return false;
      if (Array.isArray(query.$or)) {
        const matched = query.$or.some(
          (cond) =>
            (cond.requesterId && doc.requesterId === cond.requesterId) ||
            (cond.recipientId && doc.recipientId === cond.recipientId),
        );
        if (!matched) return false;
      }
      return true;
    });
    return chainableLean(out);
  };

  ChatRoom.find = (query = {}) => {
    const out = rooms.filter((room) => {
      if (query.roomType) {
        if (typeof query.roomType === 'string' && room.roomType !== query.roomType) return false;
        if (query.roomType.$in && !query.roomType.$in.includes(room.roomType)) return false;
      }
      if (query.participantIds) {
        if (typeof query.participantIds === 'string' && !room.participantIds.includes(query.participantIds)) {
          return false;
        }
        if (
          query.participantIds.$in &&
          !query.participantIds.$in.some((id) => room.participantIds.includes(id))
        ) {
          return false;
        }
      }
      return true;
    });
    return chainableLean(out);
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

  User.findById = (id) => chainableLean(users.get(String(id)) || null);
  Message.findOne = () => chainableLean(null);
  Message.countDocuments = async () => 0;
  Message.aggregate = async () => [];
  RescueIncident.find = () => chainableLean([]);
  EmergencyLog.find = () => chainableLean([]);

  users.set('u_me', {
    _id: 'u_me',
    fullName: 'Đoàn Minh Quân',
    role: 'hero',
    isActive: true,
    blockedHeroIds: [],
  });
  users.set('u_admin', {
    _id: 'u_admin',
    fullName: 'SafeSolo Admin',
    role: 'admin',
    isActive: true,
    blockedHeroIds: [],
  });
  users.set('u_friend_close', {
    _id: 'u_friend_close',
    fullName: 'Cát Tường',
    role: 'user',
    isActive: true,
    blockedHeroIds: [],
  });
  users.set('u_friend_family', {
    _id: 'u_friend_family',
    fullName: 'Mẹ Hoa',
    role: 'user',
    isActive: true,
    blockedHeroIds: [],
  });
  users.set('u_stranger', {
    _id: 'u_stranger',
    fullName: 'Bà Hoàng Thị Mai',
    role: 'user',
    isActive: true,
    blockedHeroIds: [],
  });
  users.set('u_pending', {
    _id: 'u_pending',
    fullName: 'Võ Nhật Huy',
    role: 'user',
    isActive: true,
    blockedHeroIds: [],
  });
  users.set('u_blocked', {
    _id: 'u_blocked',
    fullName: 'Người Bị Chặn',
    role: 'user',
    isActive: true,
    blockedHeroIds: [],
  });

  connections.push(
    {
      _id: 'conn_1',
      requesterId: 'u_me',
      recipientId: 'u_friend_close',
      status: 'ACCEPTED',
      relationshipType: 'CLOSE_FRIEND',
    },
    {
      _id: 'conn_2',
      requesterId: 'u_friend_family',
      recipientId: 'u_me',
      status: 'ACCEPTED',
      relationshipType: 'GUARDIAN_SOS',
    },
    {
      _id: 'conn_3',
      requesterId: 'u_me',
      recipientId: 'u_pending',
      status: 'PENDING',
      relationshipType: 'CLOSE_FRIEND',
    },
    {
      _id: 'conn_4',
      requesterId: 'u_me',
      recipientId: 'u_blocked',
      status: 'BLOCKED',
      relationshipType: 'CLOSE_FRIEND',
    },
    {
      _id: 'conn_admin_friend',
      requesterId: 'u_admin',
      recipientId: 'u_friend_close',
      status: 'ACCEPTED',
      relationshipType: 'CLOSE_FRIEND',
    },
  );

  const now = Date.now();
  rooms.push(
    {
      _id: 'room_friend_close',
      roomType: 'DIRECT',
      status: 'ACTIVE',
      participantIds: ['u_me', 'u_friend_close'],
      updatedAt: new Date(now - 1000),
    },
    {
      _id: 'room_friend_family',
      roomType: 'DIRECT',
      status: 'ACTIVE',
      participantIds: ['u_me', 'u_friend_family'],
      updatedAt: new Date(now - 2000),
    },
    {
      _id: 'room_stranger',
      roomType: 'DIRECT',
      status: 'ACTIVE',
      participantIds: ['u_me', 'u_stranger'],
      updatedAt: new Date(now - 3000),
    },
    {
      _id: 'room_pending',
      roomType: 'DIRECT',
      status: 'ACTIVE',
      participantIds: ['u_me', 'u_pending'],
      updatedAt: new Date(now - 4000),
    },
    {
      _id: 'room_admin_direct_unfriended',
      roomType: 'DIRECT',
      status: 'ACTIVE',
      participantIds: ['u_me', 'u_admin'],
      updatedAt: new Date(now - 5000),
    },
    {
      _id: 'room_blocked',
      roomType: 'DIRECT',
      status: 'ACTIVE',
      participantIds: ['u_me', 'u_blocked'],
      updatedAt: new Date(now - 6000),
    },
    {
      _id: 'room_family_own',
      roomType: 'GROUP',
      title: 'Gia đình SafeSolo',
      status: 'ACTIVE',
      participantIds: ['u_me', 'u_friend_family'],
      metadata: { isFamilyCircle: true, ownerId: 'u_me' },
      updatedAt: new Date(now - 7000),
    },
    {
      _id: 'room_family_other',
      roomType: 'GROUP',
      title: 'Gia đình SafeSolo',
      status: 'ACTIVE',
      participantIds: ['u_me', 'u_friend_family'],
      metadata: { isFamilyCircle: true, ownerId: 'u_friend_family' },
      updatedAt: new Date(now - 8000),
    },
    {
      _id: 'room_sos_1',
      roomType: 'INCIDENT',
      title: 'Phòng Cứu Hộ SOS',
      status: 'ACTIVE',
      participantIds: ['u_me', 'u_stranger'],
      updatedAt: new Date(now - 9000),
    },
  );

  function restore() {
    FriendConnection.find = orig.connFind;
    ChatRoom.find = orig.roomFind;
    User.find = orig.userFind;
    User.findById = orig.userFindById;
    Message.findOne = orig.msgFindOne;
    Message.countDocuments = orig.msgCountDocuments;
    Message.aggregate = orig.msgAggregate;
    RescueIncident.find = orig.incidentFind;
    EmergencyLog.find = orig.logFind;
  }

  return { restore };
}

test('Nhóm 73.1: getChatContacts defaults to ACCEPTED friends only for both regular users and Admin', async () => {
  const h = createHarness();
  try {
    const myContacts = await chatService.getChatContacts('u_me', null);
    const myIds = myContacts.map((c) => c.id).sort();
    assert.deepEqual(myIds, ['u_friend_close', 'u_friend_family']);
    assert.ok(myContacts.every((c) => c.isFriend === true && c.relationStatus === 'ACCEPTED'));

    // Admin by default ONLY sees accepted friends, NOT 50 random users!
    const adminDefaultContacts = await chatService.getChatContacts('u_admin', null);
    assert.deepEqual(adminDefaultContacts.map((c) => c.id), ['u_friend_close']);

    // Opt-in includeAdminDirectory=true still returns non-friend directory users for Admin
    const adminDirContacts = await chatService.getChatContacts('u_admin', null, {
      includeAdminDirectory: true,
    });
    assert.ok(adminDirContacts.some((c) => c.id === 'u_me'));
    assert.ok(adminDirContacts.some((c) => c.id === 'u_stranger'));
  } finally {
    h.restore();
  }
});

test('Nhóm 73.2: getInbox classifies rooms into FRIENDS/FAMILY/SOS/UNFRIENDED/BLOCKED, disambiguates duplicate family titles & honors scope', async () => {
  const h = createHarness();
  try {
    const allRooms = await chatService.getInbox('u_me', null);
    const byId = new Map(allRooms.map((r) => [String(r.id), r]));

    assert.equal(byId.get('room_friend_close').chatCategory, 'FRIENDS');
    assert.equal(byId.get('room_friend_close').isMutualFriend, true);
    assert.equal(byId.get('room_friend_close').isUnfriendedDirect, false);

    assert.equal(byId.get('room_friend_family').chatCategory, 'FRIENDS');
    assert.equal(byId.get('room_friend_family').isFamilyContact, true);
    assert.equal(byId.get('room_friend_family').isMutualFriend, true);

    assert.equal(byId.get('room_stranger').chatCategory, 'UNFRIENDED');
    assert.equal(byId.get('room_stranger').isMutualFriend, false);
    assert.equal(byId.get('room_stranger').isUnfriendedDirect, true);

    assert.equal(byId.get('room_pending').chatCategory, 'UNFRIENDED');
    assert.equal(byId.get('room_admin_direct_unfriended').chatCategory, 'UNFRIENDED');
    assert.equal(byId.get('room_admin_direct_unfriended').isAdminDirect, true);
    assert.equal(byId.get('room_admin_direct_unfriended').isMutualFriend, false);

    assert.equal(byId.get('room_blocked').chatCategory, 'BLOCKED');
    assert.equal(byId.get('room_blocked').isBlocked, true);

    assert.equal(byId.get('room_family_own').chatCategory, 'FAMILY');
    assert.equal(byId.get('room_family_own').displayTitle, 'Gia đình SafeSolo');
    assert.equal(byId.get('room_family_other').chatCategory, 'FAMILY');
    assert.equal(byId.get('room_family_other').displayTitle, 'Gia đình · Mẹ Hoa');

    assert.equal(byId.get('room_sos_1').chatCategory, 'SOS');

    // Scope filters
    const friendsOnly = await chatService.getInbox('u_me', null, { scope: 'friends' });
    assert.deepEqual(
      friendsOnly.map((r) => r.id).sort(),
      ['room_friend_close', 'room_friend_family'],
    );

    const familyOnly = await chatService.getInbox('u_me', null, { scope: 'family' });
    assert.deepEqual(
      familyOnly.map((r) => r.id).sort(),
      ['room_family_other', 'room_family_own', 'room_friend_family'],
    );

    const sosOnly = await chatService.getInbox('u_me', null, { scope: 'sos' });
    assert.deepEqual(sosOnly.map((r) => r.id), ['room_sos_1']);

    const unfriendedOnly = await chatService.getInbox('u_me', null, { scope: 'unfriended' });
    assert.deepEqual(
      unfriendedOnly.map((r) => r.id).sort(),
      ['room_admin_direct_unfriended', 'room_pending', 'room_stranger'],
    );
  } finally {
    h.restore();
  }
});
