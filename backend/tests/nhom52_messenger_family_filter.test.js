/* eslint-disable no-console */
const assert = require('assert');

const User = require('../src/models/User');
const ChatRoom = require('../src/models/ChatRoom');
const Message = require('../src/models/Message');
const FriendConnection = require('../src/models/FriendConnection');
const GuardianRelationship = require('../src/models/GuardianRelationship');

const chatService = require('../src/services/chatService');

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
  return {
    sockets: { adapter: { rooms: new Map() } },
    to() {
      return { emit() {} };
    },
  };
}

async function runTests() {
  let passed = 0;
  async function test(name, fn) {
    await fn();
    passed += 1;
    console.log(`  ✔ ${name}`);
  }

  console.log('=== NHÓM 52 BACKEND TESTS: Family & Unaccepted Contact Filter ===');

  await test('1. _resolveFamilyMemberIds includes ACCEPTED GUARDIAN_SOS, ACTIVE GuardianRelationship, VERIFIED ICE & excludes PENDING/BLOCKED/CLOSE_FRIEND', async () => {
    const origFriendFind = FriendConnection.find;
    const origGuardFind = GuardianRelationship.find;
    const origUserFindById = User.findById;
    const origUserFind = User.find;

    try {
      const connections = [
        { requesterId: 'u_me', recipientId: 'u_mom', status: 'ACCEPTED', relationshipType: 'GUARDIAN_SOS' },
        { requesterId: 'u_me', recipientId: 'u_pending_guard', status: 'PENDING', relationshipType: 'GUARDIAN_SOS' },
        { requesterId: 'u_me', recipientId: 'u_close_friend', status: 'ACCEPTED', relationshipType: 'CLOSE_FRIEND' },
        { requesterId: 'u_me', recipientId: 'u_blocked_guard', status: 'BLOCKED', relationshipType: 'GUARDIAN_SOS' },
      ];

      FriendConnection.find = (query) => {
        const filtered = connections.filter((c) => {
          if (query?.status) {
            if (typeof query.status === 'string' && c.status !== query.status) return false;
            if (Array.isArray(query.status?.$in) && !query.status.$in.includes(c.status)) return false;
          }
          if (query?.relationshipType && c.relationshipType !== query.relationshipType) return false;
          return true;
        });
        return chainableLean(filtered);
      };

      GuardianRelationship.find = () =>
        chainableLean([
          { requesterId: 'u_me', guardianId: 'u_dad_rel', status: 'ACTIVE' },
          // Blocked peer must STILL be excluded even if a stale GuardianRelationship exists!
          { requesterId: 'u_me', guardianId: 'u_blocked_guard', status: 'ACTIVE' },
          { requesterId: 'u_me', guardianId: 'u_pending_rel', status: 'PENDING' },
        ]);

      User.findById = (id) =>
        chainableLean({
          _id: id,
          fullName: 'Me User',
          emergencyContacts: [
            { userId: 'u_ice_verified', name: 'Anh Hai', phone: '0901112222', verificationStatus: 'VERIFIED' },
            { userId: 'u_ice_pending', name: 'Người nhập 1 chiều', phone: '0903334444', verificationStatus: 'PENDING' },
            { userId: 'u_ice_missing', name: 'Chưa xác nhận', phone: '0905556666' },
          ],
        });

      User.find = () =>
        chainableLean([
          { _id: 'u_mom', fullName: 'Mẹ', phoneNumber: '0900000001' },
          { _id: 'u_dad_rel', fullName: 'Bố', phoneNumber: '0900000002' },
          { _id: 'u_blocked_guard', fullName: 'Đã chặn', phoneNumber: '0900000003' },
          { _id: 'u_ice_verified', fullName: 'Anh Hai', phoneNumber: '0901112222' },
          { _id: 'u_ice_pending', fullName: 'Pending ICE', phoneNumber: '0903334444' },
          { _id: 'u_ice_missing', fullName: 'Missing ICE', phoneNumber: '0905556666' },
        ]);

      const members = await chatService._resolveFamilyMemberIds('u_me');
      const sorted = [...members].sort();

      assert.deepStrictEqual(
        sorted,
        ['u_dad_rel', 'u_ice_verified', 'u_me', 'u_mom'],
        `Unexpected family members: ${JSON.stringify(sorted)}`,
      );
      assert.ok(!members.includes('u_pending_guard'), 'PENDING GUARDIAN_SOS must NOT be included');
      assert.ok(!members.includes('u_close_friend'), 'CLOSE_FRIEND must NOT be included');
      assert.ok(!members.includes('u_blocked_guard'), 'BLOCKED user must NOT be included even with GuardianRelationship');
      assert.ok(!members.includes('u_pending_rel'), 'PENDING GuardianRelationship must NOT be included');
      assert.ok(!members.includes('u_ice_pending'), 'Unverified PENDING emergencyContact must NOT be included');
      assert.ok(!members.includes('u_ice_missing'), 'emergencyContact without VERIFIED must NOT be included');
    } finally {
      FriendConnection.find = origFriendFind;
      GuardianRelationship.find = origGuardFind;
      User.findById = origUserFindById;
      User.find = origUserFind;
    }
  });

  await test('2. getInbox marks isFamilyContact=false for PENDING/REJECTED/BLOCKED GUARDIAN_SOS and true only for ACCEPTED', async () => {
    const origRoomFind = ChatRoom.find;
    const origFriendFind = FriendConnection.find;
    const origUserFind = User.find;
    const origMsgFindOne = Message.findOne;
    const origMsgCount = Message.countDocuments;

    try {
      const now = new Date();
      ChatRoom.find = () =>
        chainableLean([
          {
            _id: 'room_pending',
            roomType: 'DIRECT',
            status: 'ACTIVE',
            participantIds: ['u_me', 'u_pending_fam'],
            updatedAt: now,
            createdAt: now,
          },
          {
            _id: 'room_blocked',
            roomType: 'DIRECT',
            status: 'ACTIVE',
            participantIds: ['u_me', 'u_blocked_fam'],
            updatedAt: now,
            createdAt: now,
          },
          {
            _id: 'room_accepted',
            roomType: 'DIRECT',
            status: 'ACTIVE',
            participantIds: ['u_me', 'u_accepted_fam'],
            updatedAt: now,
            createdAt: now,
          },
        ]);

      FriendConnection.find = () =>
        chainableLean([
          { _id: 'c1', requesterId: 'u_me', recipientId: 'u_pending_fam', status: 'PENDING', relationshipType: 'GUARDIAN_SOS' },
          { _id: 'c2', requesterId: 'u_me', recipientId: 'u_blocked_fam', status: 'BLOCKED', relationshipType: 'GUARDIAN_SOS' },
          { _id: 'c3', requesterId: 'u_me', recipientId: 'u_accepted_fam', status: 'ACCEPTED', relationshipType: 'GUARDIAN_SOS' },
        ]);

      User.find = () =>
        chainableLean([
          { _id: 'u_pending_fam', fullName: 'Chờ kết bạn' },
          { _id: 'u_blocked_fam', fullName: 'Đã chặn' },
          { _id: 'u_accepted_fam', fullName: 'Mẹ Hoa' },
        ]);

      Message.findOne = () => chainableLean(null);
      Message.countDocuments = async () => 0;

      const rooms = await chatService.getInbox('u_me', makeFakeIo());
      const byId = new Map(rooms.map((r) => [r.id, r]));

      assert.strictEqual(byId.get('room_pending').isFriend, false);
      assert.strictEqual(byId.get('room_pending').isFamilyContact, false);
      assert.strictEqual(byId.get('room_blocked').isFriend, false);
      assert.strictEqual(byId.get('room_blocked').isFamilyContact, false);
      assert.strictEqual(byId.get('room_accepted').isFriend, true);
      assert.strictEqual(byId.get('room_accepted').isFamilyContact, true);
    } finally {
      ChatRoom.find = origRoomFind;
      FriendConnection.find = origFriendFind;
      User.find = origUserFind;
      Message.findOne = origMsgFindOne;
      Message.countDocuments = origMsgCount;
    }
  });

  console.log(`ALL ${passed} NHÓM 52 BACKEND TESTS PASSED!`);
}

runTests().catch((err) => {
  console.error('Nhóm 52 Backend test suite FAILED:', err);
  process.exit(1);
});
