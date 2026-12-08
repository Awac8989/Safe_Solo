const { describe, test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const User = require('../src/models/User');
const FriendConnection = require('../src/models/FriendConnection');
const GuardianRelationship = require('../src/models/GuardianRelationship');
const ChatRoom = require('../src/models/ChatRoom');
const EmergencyMemo = require('../src/models/EmergencyMemo');
const RescueIncident = require('../src/models/RescueIncident');
const SocialPost = require('../src/models/SocialPost');
const HeroInsurancePolicy = require('../src/models/HeroInsurancePolicy');

const fcmService = require('../src/services/fcmService');
const emergencyService = require('../src/services/emergencyService');
const chatService = require('../src/services/chatService');
const socialService = require('../src/services/socialService');
const guardianService = require('../src/services/guardianService');
const heroShieldService = require('../src/services/heroShieldService');
const vitalityService = require('../src/services/vitalityService');
const guardianResolverService = require('../src/services/guardianResolverService');
const friendService = require('../src/services/friendService');
const systemLogService = require('../src/services/systemLogService');
const { encryptEmergencyMemoPayload } = require('../src/lib/sensitivePayloadCodec');

function chainableLean(result) {
  return {
    sort() { return this; },
    select() { return this; },
    limit() { return this; },
    lean: async () => result,
  };
}

describe('Nhóm 58 (Gói D): FCM push coverage, Privacy, Family room, Honest status, Invites & Vitality', () => {
  test('1. fcmService.shouldBroadcastEvent covers SOS/CRITICAL/HERO/CALL events & getGuardianTokens merges GUARDIAN_SOS', async () => {
    assert.equal(fcmService.shouldBroadcastEvent({ status: 'SOS_BROADCASTED', level: 'INFO' }), true);
    assert.equal(fcmService.shouldBroadcastEvent({ status: 'GUARDIAN_SOS', level: 'INFO' }), true);
    assert.equal(fcmService.shouldBroadcastEvent({ status: 'HERO_DISPATCH_REQUEST', level: 'INFO' }), true);
    assert.equal(fcmService.shouldBroadcastEvent({ status: 'INCOMING_CALL', level: 'INFO' }), true);
    assert.equal(fcmService.shouldBroadcastEvent({ status: 'OTHER', level: 'CRITICAL' }), true);

    const origGR = GuardianRelationship.find;
    const origFC = FriendConnection.find;
    const origUF = User.find;
    try {
      GuardianRelationship.find = () => chainableLean([{ requesterId: 'u1', guardianId: 'g-legacy', status: 'ACCEPTED' }]);
      FriendConnection.find = () => chainableLean([{ requesterId: 'u1', recipientId: 'g-modern', status: 'ACCEPTED', relationshipType: 'GUARDIAN_SOS' }]);
      User.find = () => chainableLean([
        { _id: 'g-legacy', pushTokens: ['tok-legacy'] },
        { _id: 'g-modern', pushTokens: ['tok-modern'] },
      ]);
      const tokens = await fcmService.getGuardianTokens('u1');
      assert.deepEqual(tokens.sort(), ['tok-legacy', 'tok-modern']);
    } finally {
      GuardianRelationship.find = origGR;
      FriendConnection.find = origFC;
      User.find = origUF;
    }

    const origUFindById = User.findById;
    try {
      User.findById = () => chainableLean({ _id: 'callee-1', pushTokens: ['tok-callee'] });
      const res = await fcmService.sendIncomingCallPush('callee-1', {
        callId: 'c-58',
        callerId: 'u1',
        callerName: 'Alice',
        callType: 'VIDEO',
      });
      assert.equal(res.skipped, true);
    } finally {
      User.findById = origUFindById;
    }
  });

  test('2. emergencyService.createEmergencyMemo decrypts memo via mapMemo before posting chat VOICE_NOTE', async () => {
    const origU = User.findById;
    const origInc = RescueIncident.findById;
    const origMemoCreate = EmergencyMemo.create;
    const origMemoCount = EmergencyMemo.countDocuments;
    const origGetRoom = chatService.getChatRoomByIncident;
    const origCreateMsg = chatService.createMessage;
    const origBroadcast = chatService.broadcastMessage;
    const origSysLog = systemLogService.createLog;

    let capturedContent = null;
    let capturedMeta = null;
    try {
      User.findById = async () => ({ _id: 'u-memo', fullName: 'Victim 58', batteryLevel: 80 });
      RescueIncident.findById = async () => ({ _id: 'inc-58' });
      EmergencyMemo.create = async (doc) => ({
        ...doc,
        _id: 'memo-58',
        createdAt: new Date(),
        encryptedPayload: encryptEmergencyMemoPayload({
          incidentId: 'inc-58',
          victimName: 'Victim 58',
          approxAddress: 'Quận 1, TP.HCM',
          contentUrl: '/uploads/voice/sos58.m4a',
          transcript: 'Cứu tôi ở tầng 3',
        }),
      });
      EmergencyMemo.countDocuments = async () => 1;
      chatService.getChatRoomByIncident = async () => ({ _id: 'room-inc-58' });
      chatService.createMessage = async (_roomId, _uid, _type, content, meta) => {
        capturedContent = content;
        capturedMeta = meta;
        return { _id: 'msg-58', content, metadata: meta };
      };
      chatService.broadcastMessage = async () => {};
      systemLogService.createLog = async () => {};

      await emergencyService.createEmergencyMemo('u-memo', {
        incidentId: 'inc-58',
        duration: 12,
        lat: 10.77,
        lng: 106.7,
        approxAddress: 'Quận 1, TP.HCM',
        contentUrl: '/uploads/voice/sos58.m4a',
        transcript: 'Cứu tôi ở tầng 3',
      });

      assert.equal(capturedContent, '/uploads/voice/sos58.m4a');
      assert.equal(capturedMeta.transcript, 'Cứu tôi ở tầng 3');
      assert.equal(capturedMeta.approxAddress, 'Quận 1, TP.HCM');
    } finally {
      User.findById = origU;
      RescueIncident.findById = origInc;
      EmergencyMemo.create = origMemoCreate;
      EmergencyMemo.countDocuments = origMemoCount;
      chatService.getChatRoomByIncident = origGetRoom;
      chatService.createMessage = origCreateMsg;
      chatService.broadcastMessage = origBroadcast;
      systemLogService.createLog = origSysLog;
    }
  });

  test('3. chatService.syncFamilyRoomParticipants isolates Family room by metadata.ownerId', async () => {
    const origResolve = chatService._resolveFamilyMemberIds;
    const origFindOne = ChatRoom.findOne;
    const origFind = ChatRoom.find;
    const origCreate = ChatRoom.create;

    let createdDoc = null;
    try {
      chatService._resolveFamilyMemberIds = async () => ['u-owner-b', 'u-shared-guardian'];
      ChatRoom.findOne = () => ({ sort: async () => null });
      ChatRoom.find = () => ({
        sort: async () => [
          {
            _id: 'room-owner-a',
            roomType: 'GROUP',
            participantIds: ['u-owner-a', 'u-owner-b', 'u-shared-guardian'],
            metadata: { isFamilyCircle: true, ownerId: 'u-owner-a' },
          },
        ],
      });
      ChatRoom.create = async (doc) => {
        createdDoc = { ...doc, _id: 'room-owner-b' };
        return createdDoc;
      };

      const res = await chatService.syncFamilyRoomParticipants('u-owner-b', null);
      assert.equal(res._id, 'room-owner-b');
      assert.equal(createdDoc.metadata.ownerId, 'u-owner-b');
    } finally {
      chatService._resolveFamilyMemberIds = origResolve;
      ChatRoom.findOne = origFindOne;
      ChatRoom.find = origFind;
      ChatRoom.create = origCreate;
    }
  });

  test('4. socialService never leaks FAMILY-only posts to FRIENDS and caps repost visibility', async () => {
    const origGraph = socialService.resolveSocialGraph;
    const origPostFindById = SocialPost.findById;
    const origAssertView = socialService.assertCanViewPost;
    const origCreatePost = socialService.createPost;

    const emittedRooms = [];
    const fakeIo = {
      to(room) {
        emittedRooms.push(room);
        return {
          to(r2) {
            emittedRooms.push(r2);
            return this;
          },
          emit() {},
        };
      },
    };

    try {
      socialService.resolveSocialGraph = async () => ({
        friendIds: new Set(['u-friend-only']),
        familyIds: new Set(), // empty family
        blockedIds: new Set(),
      });

      await socialService.emitScopedSocialEvent(
        fakeIo,
        { authorId: 'u-author', visibility: 'FAMILY' },
        'social:post_created',
        {},
      );
      assert.deepEqual(emittedRooms, ['user:u-author']);

      let createdVisibility = null;
      SocialPost.findById = async () => ({
        _id: 'post-fam-1',
        authorId: 'u-author',
        authorName: 'Mom',
        category: 'STATUS',
        visibility: 'FAMILY',
        content: 'Private family note',
        repostCount: 0,
        async save() {},
      });
      socialService.assertCanViewPost = async () => ({ blockedIds: new Set() });
      socialService.createPost = async (_uid, payload) => {
        createdVisibility = payload.visibility;
        return payload;
      };

      await socialService.repostPost('u-child', 'post-fam-1', { visibility: 'COMMUNITY' }, null);
      assert.equal(createdVisibility, 'FAMILY');
    } finally {
      socialService.resolveSocialGraph = origGraph;
      SocialPost.findById = origPostFindById;
      socialService.assertCanViewPost = origAssertView;
      socialService.createPost = origCreatePost;
    }
  });

  test('5. guardianService reports UNCONFIGURED honestly & heroShieldService skips demo seed in production', async () => {
    const origZalo = process.env.ZALO_OA_ACCESS_TOKEN;
    const origSms = process.env.SMS_WEBHOOK_URL;
    const origTwilio = process.env.TWILIO_ACCOUNT_SID;
    const origEsms = process.env.ESMS_API_KEY;
    const origStringee = process.env.STRINGEE_API_KEY;
    const origEnv = process.env.NODE_ENV;
    const origSeeds = process.env.ENABLE_DEMO_SEEDS;
    const origUFind = User.findById;
    const origGRFind = GuardianRelationship.find;
    const origPolicyFind = HeroInsurancePolicy.find;
    const origUserList = User.find;

    try {
      delete process.env.ZALO_OA_ACCESS_TOKEN;
      delete process.env.SMS_WEBHOOK_URL;
      delete process.env.TWILIO_ACCOUNT_SID;
      delete process.env.ESMS_API_KEY;
      delete process.env.STRINGEE_API_KEY;
      User.findById = () => chainableLean({ _id: 'u-58', emergencyContacts: [] });
      GuardianRelationship.find = () => chainableLean([]);
      const status = await guardianService.getOmnichannelStatus('u-58');
      const zalo = status.channels.find((c) => c.id === 'zalo_zns');
      const sms = status.channels.find((c) => c.id === 'sms_gateway');
      const voice = status.channels.find((c) => c.id === 'voice_call');
      assert.equal(zalo.status, 'UNCONFIGURED');
      assert.equal(zalo.ok, false);
      assert.equal(sms.status, 'UNCONFIGURED');
      assert.equal(voice.status, 'UNCONFIGURED');

      process.env.NODE_ENV = 'production';
      delete process.env.ENABLE_DEMO_SEEDS;
      HeroInsurancePolicy.find = () => chainableLean([]);
      User.find = () => chainableLean([]);
      const policies = await heroShieldService.getPoliciesByHero('hero-58');
      assert.deepEqual(policies, []);
    } finally {
      if (origZalo !== undefined) process.env.ZALO_OA_ACCESS_TOKEN = origZalo;
      if (origSms !== undefined) process.env.SMS_WEBHOOK_URL = origSms;
      if (origTwilio !== undefined) process.env.TWILIO_ACCOUNT_SID = origTwilio;
      if (origEsms !== undefined) process.env.ESMS_API_KEY = origEsms;
      if (origStringee !== undefined) process.env.STRINGEE_API_KEY = origStringee;
      process.env.NODE_ENV = origEnv;
      if (origSeeds !== undefined) process.env.ENABLE_DEMO_SEEDS = origSeeds;
      User.findById = origUFind;
      GuardianRelationship.find = origGRFind;
      HeroInsurancePolicy.find = origPolicyFind;
      User.find = origUserList;
    }
  });

  test('6. vitalityService handles Array return from guardianResolverService.resolveGuardiansForUser', async () => {
    const origFC = FriendConnection.find;
    const origUserFind = User.findById;
    const origResolve = guardianResolverService.resolveGuardiansForUser;
    try {
      FriendConnection.find = () => chainableLean([]);
      User.findById = () => chainableLean({ _id: 'u-vit', blockedHeroIds: [] });
      guardianResolverService.resolveGuardiansForUser = async () => [
        { userId: 'u-guardian-arr-1', name: 'Mom' },
      ];
      // Verify via getLeaderboard or source check if resolveScopeUserIds is internal
      const vitSrc = fs.readFileSync(path.join(__dirname, '../src/services/vitalityService.js'), 'utf8');
      assert.match(vitSrc, /Array\.isArray\(guardians\)/);
      assert.doesNotMatch(vitSrc, /catch\(\(\) => \(\{ guardians: \[\] \}\)\)/);
    } finally {
      FriendConnection.find = origFC;
      User.findById = origUserFind;
      guardianResolverService.resolveGuardiansForUser = origResolve;
    }
  });

  test('7. friendService 2-way emergency invite signs, verifies, rejects tampering & accepts GUARDIAN_SOS', async () => {
    const origUFind = User.findById;
    const origUFindOne = User.findOne;
    const origFCFindOne = FriendConnection.findOne;
    const origFCCreate = FriendConnection.create;
    const origSync = chatService.syncFamilyRoomParticipants;

    let createdConn = null;
    try {
      User.findOne = () => chainableLean(null);
      User.findById = (id) => {
        const doc = id === 'u-inviter'
          ? { _id: 'u-inviter', fullName: 'Inviter 58', safeId: 'SS-1234-5678', async save() {} }
          : { _id: 'u-accepter', fullName: 'Accepter 58', safeId: 'SS-8765-4321', async save() {} };
        return Object.assign(Promise.resolve(doc), {
          select() { return { lean: async () => doc }; },
          lean: async () => doc,
        });
      };
      FriendConnection.findOne = async () => null;
      FriendConnection.create = async (doc) => {
        createdConn = { ...doc, _id: 'fc-invite-58', toObject() { return this; } };
        return createdConn;
      };
      chatService.syncFamilyRoomParticipants = async () => null;

      const invite = await friendService.createEmergencyInvite('u-inviter', { label: 'Mẹ' });
      assert.ok(invite.code.includes('.'));
      assert.equal(invite.relationshipType, 'GUARDIAN_SOS');

      const preview = await friendService.resolveEmergencyInvite(invite.code);
      assert.equal(preview.inviterId, 'u-inviter');
      assert.equal(preview.label, 'Mẹ');

      await assert.rejects(
        () => friendService.resolveEmergencyInvite(`${invite.code}tamper`),
        /Chữ ký/i,
      );

      const accepted = await friendService.acceptEmergencyInvite('u-accepter', invite.code, null);
      assert.equal(accepted.accepted, true);
      assert.equal(createdConn.status, 'ACCEPTED');
      assert.equal(createdConn.relationshipType, 'GUARDIAN_SOS');
    } finally {
      User.findById = origUFind;
      User.findOne = origUFindOne;
      FriendConnection.findOne = origFCFindOne;
      FriendConnection.create = origFCCreate;
      chatService.syncFamilyRoomParticipants = origSync;
    }
  });

  test('8. web-admin api.ts spreads ...init before headers so Authorization/x-api-key are preserved', () => {
    const apiTs = fs.readFileSync(path.join(__dirname, '../../web-admin/src/lib/api.ts'), 'utf8');
    const reqBlock = apiTs.slice(apiTs.indexOf('async function request'), apiTs.indexOf('async function request') + 450);
    assert.ok(reqBlock.indexOf('...init,') < reqBlock.indexOf('headers: {'));
  });
});
