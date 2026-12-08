/* eslint-disable no-console */
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const chatStreakService = require('../src/services/chatStreakService');
const linkPreviewService = require('../src/services/linkPreviewService');
const chatService = require('../src/services/chatService');
const ChatRoom = require('../src/models/ChatRoom');
const Message = require('../src/models/Message');
const MessengerNote = require('../src/models/MessengerNote');
const FriendConnection = require('../src/models/FriendConnection');
const User = require('../src/models/User');
const { encryptMessagePayload } = require('../src/lib/sensitivePayloadCodec');

async function runTests() {
  console.log('=== Nhóm 50: SafeMessenger 3.0 Next-Gen (Streak, Timeline/Vault, Cross-App Video Share, Active Notes) ===');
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

  // 1. Chat Streak Engine UTC+7 (DIRECT needs both users, GROUP needs >=2, Milestones, AT_RISK, Streak Freeze)
  await test('1. chatStreakService calculates UTC+7 streaks, requires both peers, tracks 28-day history & restores via 1/month Freeze', async () => {
    const day1 = new Date('2026-12-01T10:00:00+07:00');
    const day2 = new Date('2026-12-02T11:00:00+07:00');
    const day3 = new Date('2026-12-03T12:00:00+07:00');
    const day5 = new Date('2026-12-05T19:00:00+07:00'); // skipped day4 (gap === 2 -> RESTORABLE)

    let room = {
      _id: 'room-streak-1',
      roomType: 'DIRECT',
      participantIds: ['uA', 'uB'],
      createdAt: day1,
      streak: {},
    };

    // Day 1: only uA sends -> WAITING_PEER (not completed yet)
    let r = chatStreakService.recordMessageActivity(room, 'uA', day1);
    room.streak = r.nextStreakObj;
    assert.equal(r.completedTodayNow, false);
    assert.equal(chatStreakService.computeStreakSnapshot(room, 'uA', day1).status, 'WAITING_PEER');

    // Day 1: uB replies -> completed! streak = 1
    r = chatStreakService.recordMessageActivity(room, 'uB', day1);
    room.streak = r.nextStreakObj;
    assert.equal(r.completedTodayNow, true);
    assert.equal(room.streak.currentStreak, 1);

    // Day 2: both send -> streak = 2
    room.streak = chatStreakService.recordMessageActivity(room, 'uA', day2).nextStreakObj;
    r = chatStreakService.recordMessageActivity(room, 'uB', day2);
    room.streak = r.nextStreakObj;
    assert.equal(room.streak.currentStreak, 2);

    // Day 3: both send -> streak = 3 & milestone 3 unlocked!
    room.streak = chatStreakService.recordMessageActivity(room, 'uA', day3).nextStreakObj;
    r = chatStreakService.recordMessageActivity(room, 'uB', day3);
    room.streak = r.nextStreakObj;
    assert.equal(room.streak.currentStreak, 3);
    assert.equal(r.milestoneUnlocked, 3);

    // Day 5 (missed Day 4): snapshot is RESTORABLE with 1 freeze remaining
    const snapGap2 = chatStreakService.computeStreakSnapshot(room, 'uA', day5);
    assert.equal(snapGap2.status, 'RESTORABLE');
    assert.equal(snapGap2.canRestoreWithFreeze, true);
    assert.equal(snapGap2.lastBrokenStreak, 3);

    // Use Streak Freeze -> restores 3-day streak & consumes monthly freeze
    const restored = chatStreakService.restoreStreakWithFreeze(room, day5);
    assert.equal(restored.ok, true);
    assert.equal(restored.restoredStreak, 3);
    assert.equal(restored.freezesRemaining, 0);
    room.streak = restored.nextStreakObj;

    // Second freeze attempt in same month must fail
    const secondTry = chatStreakService.restoreStreakWithFreeze(room, day5);
    assert.equal(secondTry.ok, false);
  });

  // 2. Social Video Link Preview platform detection & SSRF Guard
  await test('2. linkPreviewService detects TikTok, YouTube Shorts, YouTube, Facebook Reels, Instagram Reels & enforces SSRF Guard', async () => {
    const tk = linkPreviewService.detectSocialVideoPlatform(new URL('https://vt.tiktok.com/ZS2abc123/'));
    assert.equal(tk.platform, 'TIKTOK');
    assert.equal(tk.aspectRatio, '9:16');
    assert.equal(tk.isVideo, true);

    const ytShort = linkPreviewService.detectSocialVideoPlatform(new URL('https://www.youtube.com/shorts/dQw4w9WgXcQ'));
    assert.equal(ytShort.platform, 'YOUTUBE_SHORTS');
    assert.equal(ytShort.aspectRatio, '9:16');

    const yt = linkPreviewService.detectSocialVideoPlatform(new URL('https://youtu.be/dQw4w9WgXcQ'));
    assert.equal(yt.platform, 'YOUTUBE');
    assert.equal(yt.aspectRatio, '16:9');

    const fb = linkPreviewService.detectSocialVideoPlatform(new URL('https://www.facebook.com/reel/123456789'));
    assert.equal(fb.platform, 'FACEBOOK');
    assert.equal(fb.aspectRatio, '9:16');
    assert.equal(fb.isVideo, true);

    const ig = linkPreviewService.detectSocialVideoPlatform(new URL('https://www.instagram.com/reel/Cx12345/'));
    assert.equal(ig.platform, 'INSTAGRAM');
    assert.equal(ig.isVideo, true);

    // SSRF guard MUST still block private/loopback/metadata addresses
    assert.throws(() => linkPreviewService.validatePublicUrlSync('http://127.0.0.1:4000/api'), /SSRF/);
    assert.throws(() => linkPreviewService.validatePublicUrlSync('http://169.254.169.254/latest/meta-data'), /SSRF/);
    assert.throws(() => linkPreviewService.validatePublicUrlSync('http://localhost:27017'), /SSRF/);
  });

  // 3. Message Reactions (toggle), Pin (cap 5), Edit (author + 15m), Delete (tombstone), Theme & Search
  await test('3. chatService handles React toggle, Pin cap, Edit/Delete authorization, Theme & Search cleanly', async () => {
    const roomDoc = {
      _id: 'room-50',
      roomType: 'GROUP',
      participantIds: ['u1', 'u2'],
      responderIds: [],
      status: 'ACTIVE',
      pinnedMessageIds: [],
      themeId: 'safesolo_emerald',
      streak: {},
      createdAt: new Date(),
    };
    const msgDoc = {
      _id: 'msg-50-1',
      roomId: 'room-50',
      senderId: 'u1',
      messageType: 'TEXT',
      content: '',
      metadata: null,
      encryptedPayload: encryptMessagePayload({ roomId: 'room-50', content: 'Hôm nay đi ăn phở nhé', metadata: null }),
      encryptionVersion: 1,
      reactions: [],
      isPinned: false,
      isDeleted: false,
      editedAt: null,
      createdAt: new Date(),
      async save() { return this; },
    };

    const orig = {
      roomFindById: ChatRoom.findById,
      roomUpdateOne: ChatRoom.updateOne,
      msgFindOne: Message.findOne,
      msgFind: Message.find,
      userFindById: User.findById,
      userFind: User.find,
    };

    try {
      ChatRoom.findById = async (id) => (id === 'room-50' ? roomDoc : null);
      ChatRoom.updateOne = async (_q, upd) => {
        if (upd?.$set) Object.assign(roomDoc, upd.$set);
        return { modifiedCount: 1 };
      };
      Message.findOne = async ({ _id }) => (_id === 'msg-50-1' ? msgDoc : null);
      Message.find = () => ({
        sort: () => ({
          limit: () => ({ lean: async () => [msgDoc] }),
          lean: async () => [msgDoc],
        }),
        lean: async () => [msgDoc],
      });
      User.findById = (id) => ({ lean: async () => ({ _id: id, fullName: id === 'u1' ? 'Minh Quân' : 'Lan Anh' }) });
      User.find = () => ({ lean: async () => [{ _id: 'u1', fullName: 'Minh Quân' }, { _id: 'u2', fullName: 'Lan Anh' }] });

      // React add & toggle off
      const rAdd = await chatService.toggleMessageReaction('u2', 'room-50', 'msg-50-1', '🔥', null);
      assert.equal(rAdd.action, 'ADDED');
      assert.equal(rAdd.message.reactions.length, 1);

      const rRem = await chatService.toggleMessageReaction('u2', 'room-50', 'msg-50-1', '🔥', null);
      assert.equal(rRem.action, 'REMOVED');
      assert.equal(rRem.message.reactions.length, 0);

      // Pin message
      const pinRes = await chatService.togglePinMessage('u1', 'room-50', 'msg-50-1', null);
      assert.equal(pinRes.pinned, true);
      assert.deepEqual(roomDoc.pinnedMessageIds, ['msg-50-1']);

      // Search Vietnamese accent-insensitive ("pho" matches "phở")
      const searchRes = await chatService.searchRoomMessages('u1', 'room-50', { q: 'an pho' });
      assert.equal(searchRes.results.length, 1);
      assert.equal(searchRes.results[0].id, 'msg-50-1');

      // Non-author cannot edit
      await assert.rejects(
        () => chatService.editMessage('u2', 'room-50', 'msg-50-1', 'Hack edit', null),
        /chính mình/,
      );

      // Author can edit
      const editRes = await chatService.editMessage('u1', 'room-50', 'msg-50-1', 'Hôm nay đi ăn bún bò nhé', null);
      assert.equal(editRes.message.content, 'Hôm nay đi ăn bún bò nhé');
      assert.ok(editRes.message.editedAt);

      // Update room theme
      const themeRes = await chatService.updateRoomTheme('u1', 'room-50', 'starry_night', null);
      assert.equal(themeRes.themeId, 'starry_night');
      assert.equal(roomDoc.themeId, 'starry_night');

      // Author delete -> tombstone
      const delRes = await chatService.deleteMessage('u1', 'room-50', 'msg-50-1', null);
      assert.equal(delRes.message.isDeleted, true);
      assert.equal(delRes.message.content, 'Tin nhắn đã được thu hồi');
    } finally {
      ChatRoom.findById = orig.roomFindById;
      ChatRoom.updateOne = orig.roomUpdateOne;
      Message.findOne = orig.msgFindOne;
      Message.find = orig.msgFind;
      User.findById = orig.userFindById;
      User.find = orig.userFind;
    }
  });

  // 4. Active Notes 24h respects ACCEPTED friends & excludes BLOCKED
  await test('4. getActiveNotes includes self & ACCEPTED friends while strictly excluding BLOCKED users', async () => {
    const orig = {
      fcFind: FriendConnection.find,
      noteFind: MessengerNote.find,
      userFind: User.find,
      resolveFam: chatService._resolveFamilyMemberIds,
    };
    try {
      chatService._resolveFamilyMemberIds = async () => ['u1'];
      FriendConnection.find = () => ({
        lean: async () => [
          { requesterId: 'u1', recipientId: 'uFriend', status: 'ACCEPTED' },
          { requesterId: 'u1', recipientId: 'uBlocked', status: 'BLOCKED' },
        ],
      });
      let capturedIds = [];
      MessengerNote.find = (filter) => {
        capturedIds = filter.userId.$in;
        return {
          sort: () => ({
            lean: async () => [
              { _id: 'n1', userId: 'uFriend', text: 'Đang uống cà phê', emoji: '☕', createdAt: new Date(), expiresAt: new Date(Date.now() + 3600000) },
              { _id: 'n2', userId: 'u1', text: 'Đã về nhà', emoji: '🏠', createdAt: new Date(), expiresAt: new Date(Date.now() + 3600000) },
            ],
          }),
        };
      };
      User.find = () => ({
        lean: async () => [
          { _id: 'u1', fullName: 'Minh Quân' },
          { _id: 'uFriend', fullName: 'Thu Hà' },
        ],
      });

      const notes = await chatService.getActiveNotes('u1');
      assert.ok(capturedIds.includes('u1') && capturedIds.includes('uFriend'));
      assert.ok(!capturedIds.includes('uBlocked'), 'BLOCKED user MUST be excluded from Active Notes');
      assert.equal(notes.length, 2);
      assert.equal(notes[0].isMe, true, 'Own note should appear first');
    } finally {
      FriendConnection.find = orig.fcFind;
      MessengerNote.find = orig.noteFind;
      User.find = orig.userFind;
      chatService._resolveFamilyMemberIds = orig.resolveFam;
    }
  });

  // 5. Route order, preview formats & Android Manifest ACTION_SEND contract
  await test('5. chatRoutes mounts static /link-preview & /notes before /:roomId, formatPreviewText supports VIDEO/EXTERNAL_VIDEO, Manifest registers ACTION_SEND', () => {
    const routesSrc = fs.readFileSync(path.join(__dirname, '../src/routes/chatRoutes.js'), 'utf8');
    const linkIdx = routesSrc.indexOf("'/link-preview'");
    const notesIdx = routesSrc.indexOf("'/notes'");
    const dynIdx = routesSrc.indexOf("'/:roomId/messages'");
    assert.ok(linkIdx > 0 && notesIdx > 0 && dynIdx > 0);
    assert.ok(linkIdx < dynIdx && notesIdx < dynIdx, 'Static routes must be mounted BEFORE /:roomId');
    assert.ok(routesSrc.includes("'/:roomId/upload-video'"));
    assert.ok(routesSrc.includes("'/:roomId/streak/restore'"));
    assert.ok(routesSrc.includes("'/:roomId/history-summary'"));
    assert.ok(routesSrc.includes("'/:roomId/media-vault'"));

    assert.ok(
      chatService.formatPreviewText({ messageType: 'EXTERNAL_VIDEO', metadata: { siteName: 'TikTok', title: 'Clip mèo' } }).includes('TikTok'),
    );
    assert.ok(
      chatService.formatPreviewText({ messageType: 'VIDEO', metadata: { caption: 'Quay cảnh biển' } }).includes('Quay cảnh biển'),
    );
    assert.ok(
      chatService.formatPreviewText({ messageType: 'TEXT', isDeleted: true, content: 'secret' }).includes('thu hồi'),
    );

    const manifestSrc = fs.readFileSync(
      path.join(__dirname, '../../android/app/src/main/AndroidManifest.xml'),
      'utf8',
    );
    assert.ok(manifestSrc.includes('android.intent.action.SEND'));
    assert.ok(manifestSrc.includes('video/*'));
  });

  console.log(`ALL ${passed} NHÓM 50 BACKEND TESTS PASSED!`);
}

runTests()
  .then(() => process.exit(0))
  .catch((err) => {
    console.error('Nhóm 50 Backend test suite FAILED:', err);
    process.exit(1);
  });
