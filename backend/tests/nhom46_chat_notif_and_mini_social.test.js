/* eslint-disable no-console */
const assert = require('assert');

const User = require('../src/models/User');
const ChatRoom = require('../src/models/ChatRoom');
const Message = require('../src/models/Message');
const FriendConnection = require('../src/models/FriendConnection');
const SocialPost = require('../src/models/SocialPost');

const chatService = require('../src/services/chatService');
const fcmService = require('../src/services/fcmService');
const socialService = require('../src/services/socialService');
const linkPreviewService = require('../src/services/linkPreviewService');

function chainableLean(result) {
  let current = result;
  return {
    lean: async () => current,
    select() { return this; },
    sort(spec) {
      if (Array.isArray(current) && spec && spec.createdAt) {
        const dir = spec.createdAt;
        current = [...current].sort(
          (a, b) => (new Date(a.createdAt || 0) - new Date(b.createdAt || 0)) * dir,
        );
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
  console.log('=== Nhóm 46: Chat Notifications, Unread Tracking & Mini Social (SafeFeed) ===');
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

  // In-memory stub stores
  const users = new Map();
  const rooms = new Map();
  const messages = [];
  const connections = new Map();
  const socialPosts = new Map();

  const orig = {
    UserFindById: User.findById,
    UserFind: User.find,
    ChatRoomFindById: ChatRoom.findById,
    ChatRoomFind: ChatRoom.find,
    ChatRoomUpdateOne: ChatRoom.updateOne,
    MessageCreate: Message.create,
    MessageFindOne: Message.findOne,
    MessageCountDocuments: Message.countDocuments,
    FriendConnFindOne: FriendConnection.findOne,
    FriendConnFind: FriendConnection.find,
    SocialPostCreate: SocialPost.create,
    SocialPostFind: SocialPost.find,
    SocialPostFindById: SocialPost.findById,
    SocialPostDeleteOne: SocialPost.deleteOne,
  };

  function seedUser(id, fullName, extra = {}) {
    users.set(id, {
      _id: id,
      fullName,
      phoneNumber: `0900000${id.slice(-3)}`,
      email: `${id}@safesolo.app`,
      role: 'USER',
      currentStatus: 'SAFE',
      isActive: true,
      avatar: null,
      blockedHeroIds: [],
      pushTokens: [],
      ...extra,
    });
  }

  function seedFriendship(a, b, status = 'ACCEPTED', relationshipType = 'CLOSE_FRIEND') {
    const pairKey = [a, b].sort().join('::');
    connections.set(pairKey, {
      _id: `conn_${pairKey}`,
      pairKey,
      requesterId: a,
      recipientId: b,
      status,
      relationshipType,
    });
  }

  function matchesMongoFilter(doc, filter = {}) {
    for (const [k, cond] of Object.entries(filter)) {
      if (k === '$or') {
        if (!cond.some((sub) => matchesMongoFilter(doc, sub))) return false;
        continue;
      }
      if (k === '$and') {
        if (!cond.every((sub) => matchesMongoFilter(doc, sub))) return false;
        continue;
      }
      const val = k.includes('.')
        ? k.split('.').reduce((acc, part) => (acc ? acc[part] : undefined), doc)
        : doc[k];

      if (cond instanceof RegExp) {
        if (Array.isArray(val)) {
          if (!val.some((v) => cond.test(String(v)))) return false;
        } else if (!cond.test(String(val || ''))) {
          return false;
        }
        continue;
      }
      if (cond && typeof cond === 'object' && !(cond instanceof Date)) {
        if ('$ne' in cond && val === cond.$ne) return false;
        if ('$in' in cond && !cond.$in.includes(val)) return false;
        if ('$nin' in cond && cond.$nin.includes(val)) return false;
        if ('$gt' in cond && !(new Date(val) > new Date(cond.$gt))) return false;
        if ('$lt' in cond && !(new Date(val) < new Date(cond.$lt))) return false;
        continue;
      }
      if (Array.isArray(val)) {
        if (!val.includes(cond)) return false;
      } else if (val !== cond) {
        return false;
      }
    }
    return true;
  }

  function installStubs() {
    User.findById = (id) => chainableLean(users.get(String(id)) || null);
    User.find = (q = {}) => {
      const list = [...users.values()].filter((u) => {
        if (q._id?.$in) return q._id.$in.map(String).includes(String(u._id));
        if (q.blockedHeroIds) return (u.blockedHeroIds || []).includes(q.blockedHeroIds);
        return true;
      });
      return chainableLean(list);
    };

    ChatRoom.findById = (id) => chainableLean(rooms.get(String(id)) || null);
    ChatRoom.find = (q = {}) => {
      const list = [...rooms.values()].filter((r) => matchesMongoFilter(r, q));
      return chainableLean(list);
    };
    ChatRoom.updateOne = async (filter, update) => {
      const r = rooms.get(String(filter._id));
      if (!r || !update?.$set) return { modifiedCount: 0 };
      for (const [key, val] of Object.entries(update.$set)) {
        if (key.startsWith('lastReadAtByUser.')) {
          const uid = key.slice('lastReadAtByUser.'.length);
          r.lastReadAtByUser = r.lastReadAtByUser || {};
          r.lastReadAtByUser[uid] = val;
        } else {
          r[key] = val;
        }
      }
      return { modifiedCount: 1 };
    };

    Message.create = async (data) => {
      const doc = {
        _id: `msg_${messages.length + 1}`,
        ...data,
        createdAt: data.createdAt || new Date(),
        toObject() { return { ...this }; },
      };
      messages.push(doc);
      return doc;
    };
    Message.findOne = (q = {}) => {
      const filtered = messages.filter((m) => matchesMongoFilter(m, q));
      return {
        sort() {
          return {
            lean: async () => filtered[filtered.length - 1] || null,
          };
        },
      };
    };
    Message.countDocuments = async (q = {}) => {
      return messages.filter((m) => matchesMongoFilter(m, q)).length;
    };

    FriendConnection.findOne = (q = {}) => {
      let found = null;
      if (q.pairKey) {
        const c = connections.get(q.pairKey) || null;
        if (c && (!q.status || c.status === q.status)) found = c;
      }
      return chainableLean(found);
    };
    FriendConnection.find = (q = {}) => {
      const list = [...connections.values()].filter((c) => matchesMongoFilter(c, q));
      return chainableLean(list);
    };

    SocialPost.create = async (data) => {
      const id = `post_${socialPosts.size + 1}`;
      const now = new Date(Date.now() + socialPosts.size * 1000);
      const doc = {
        _id: id,
        reactions: [],
        comments: [],
        bookmarkedBy: [],
        reports: [],
        isHidden: false,
        ...data,
        createdAt: now,
        updatedAt: now,
        async save() {
          socialPosts.set(this._id, this);
          return this;
        },
        toObject() {
          return { ...this };
        },
      };
      socialPosts.set(id, doc);
      return doc;
    };
    SocialPost.find = (q = {}) => {
      const list = [...socialPosts.values()].filter((p) => matchesMongoFilter(p, q));
      return chainableLean(list);
    };
    SocialPost.findById = async (id) => socialPosts.get(String(id)) || null;
    SocialPost.deleteOne = async (q = {}) => {
      socialPosts.delete(String(q._id));
      return { deletedCount: 1 };
    };
  }

  function restoreStubs() {
    User.findById = orig.UserFindById;
    User.find = orig.UserFind;
    ChatRoom.findById = orig.ChatRoomFindById;
    ChatRoom.find = orig.ChatRoomFind;
    ChatRoom.updateOne = orig.ChatRoomUpdateOne;
    Message.create = orig.MessageCreate;
    Message.findOne = orig.MessageFindOne;
    Message.countDocuments = orig.MessageCountDocuments;
    FriendConnection.findOne = orig.FriendConnFindOne;
    FriendConnection.find = orig.FriendConnFind;
    SocialPost.create = orig.SocialPostCreate;
    SocialPost.find = orig.SocialPostFind;
    SocialPost.findById = orig.SocialPostFindById;
    SocialPost.deleteOne = orig.SocialPostDeleteOne;
  }

  installStubs();

  try {
    seedUser('user_a', 'Minh Quân');
    seedUser('user_b', 'Lan Anh');
    seedUser('user_stranger', 'Người Lạ');
    seedUser('user_blocked', 'Tài Khoản Bị Chặn');
    seedFriendship('user_a', 'user_b', 'ACCEPTED', 'GUARDIAN_SOS');
    seedFriendship('user_a', 'user_blocked', 'BLOCKED', 'CLOSE_FRIEND');

    rooms.set('room_ab', {
      _id: 'room_ab',
      roomType: 'DIRECT',
      title: 'Minh Quân & Lan Anh',
      participantIds: ['user_a', 'user_b'],
      responderIds: [],
      status: 'ACTIVE',
      lastReadAtByUser: {},
      createdAt: new Date(Date.now() - 60000),
      updatedAt: new Date(Date.now() - 60000),
    });

    // ─── PILLAR 1: CHAT NOTIFICATIONS & UNREAD TRACKING ────────────────────────
    await test('1. chatService.createMessage() enriches message without ReferenceError & hides PII', async () => {
      const msg = await chatService.createMessage('room_ab', 'user_a', 'TEXT', 'Chào Lan Anh, về tới nhà chưa?');
      assert.strictEqual(msg.senderName, 'Minh Quân');
      assert.strictEqual(msg.content, 'Chào Lan Anh, về tới nhà chưa?');
      assert.strictEqual(msg.senderPhone, '');
      assert.ok(msg.sender && msg.sender.fullName === 'Minh Quân');
    });

    await test('2. chatService.broadcastMessage() chains targets once & sends inbox:updated only to non-sender', async () => {
      const io = makeFakeIo();
      const msg = await chatService.createMessage('room_ab', 'user_a', 'TEXT', 'Nhớ ăn cơm nhé!');
      await chatService.broadcastMessage(io, 'room_ab', msg);

      const newMsgEmits = io.emissions.filter((e) => e.event === 'new_message');
      assert.strictEqual(newMsgEmits.length, 1, 'Must emit single deduplicated chained new_message');
      assert.deepStrictEqual(
        newMsgEmits[0].targets.sort(),
        ['room_ab', 'user:user_a', 'user:user_b'].sort(),
      );

      const inboxEmits = io.emissions.filter((e) => e.event === 'inbox:updated');
      assert.strictEqual(inboxEmits.length, 1);
      assert.deepStrictEqual(inboxEmits[0].targets, ['user:user_b']);
      assert.strictEqual(inboxEmits[0].payload.senderName, 'Minh Quân');
    });

    await test('3. getInbox() returns accurate unreadCount & markRoomRead() resets unread to 0', async () => {
      const inboxBefore = await chatService.getInbox('user_b');
      const roomBefore = inboxBefore.find((r) => r.id === 'room_ab');
      assert.ok(roomBefore, 'Room must appear in user_b inbox');
      assert.strictEqual(roomBefore.unreadCount, 2, 'user_b has 2 unread messages from user_a');

      // Sender's own messages must NOT count as unread for sender
      const senderInbox = await chatService.getInbox('user_a');
      const senderRoom = senderInbox.find((r) => r.id === 'room_ab');
      assert.strictEqual(senderRoom.unreadCount, 0);

      // user_b marks room read
      const res = await chatService.markRoomRead('user_b', 'room_ab');
      assert.strictEqual(res.unreadCount, 0);

      const inboxAfter = await chatService.getInbox('user_b');
      const roomAfter = inboxAfter.find((r) => r.id === 'room_ab');
      assert.strictEqual(roomAfter.unreadCount, 0, 'Unread count must drop to 0 after markRoomRead');
    });

    await test('4. fcmService.sendChatMessagePush() exports cleanly & chatService formats SOCIAL_SHARE', async () => {
      assert.strictEqual(typeof fcmService.sendChatMessagePush, 'function');
      const pushRes = await fcmService.sendChatMessagePush({
        recipientIds: ['user_b'],
        roomId: 'room_ab',
        senderId: 'user_a',
        senderName: 'Minh Quân',
        preview: 'Hello',
      });
      assert.strictEqual(pushRes.skipped, true);
      const preview = chatService.formatPreviewText({
        messageType: 'SOCIAL_SHARE',
        content: 'Canh bí đỏ nấu tôm',
      });
      assert.ok(preview.includes('Canh bí đỏ nấu tôm'));
    });

    // ─── PILLAR 3: MINI SOCIAL NETWORK (SAFEFEED) ──────────────────────────────
    await test('5. linkPreviewService blocks SSRF private/loopback URLs & parses YouTube IDs', async () => {
      for (const badUrl of [
        'http://127.0.0.1:5000/api',
        'http://localhost/admin',
        'http://169.254.169.254/latest/meta-data/',
        'http://192.168.1.1/router',
        'http://10.0.0.1/internal',
        'ftp://example.com/file',
      ]) {
        assert.throws(
          () => linkPreviewService.validatePublicUrlSync(badUrl),
          /SSRF|http|không hợp lệ/i,
          `Must block ${badUrl}`,
        );
      }

      const yt1 = linkPreviewService.extractYouTubeVideoId(new URL('https://youtu.be/dQw4w9WgXcQ'));
      const yt2 = linkPreviewService.extractYouTubeVideoId(new URL('https://www.youtube.com/shorts/abcdefghijk'));
      assert.strictEqual(yt1, 'dQw4w9WgXcQ');
      assert.strictEqual(yt2, 'abcdefghijk');
    });

    await test('6. socialService creates MUSIC, RECIPE, NEWS, VIDEO posts with scoped Socket fan-out', async () => {
      const io = makeFakeIo();
      io.setOnlineUser('user_a');
      io.setOnlineUser('user_b');
      io.setOnlineUser('user_stranger');
      io.setOnlineUser('user_blocked');

      const recipePost = await socialService.createPost(
        'user_a',
        {
          category: 'RECIPE',
          visibility: 'FRIENDS',
          title: 'Canh bí đỏ nấu tôm',
          content: 'Món tối ấm bụng dễ làm cho người ở một mình!',
          tags: ['monngon', 'songmotminh'],
          recipe: {
            dishName: 'Canh bí đỏ nấu tôm',
            prepMinutes: 10,
            cookMinutes: 20,
            servings: 2,
            difficulty: 'EASY',
            ingredients: ['300g bí đỏ', '150g tôm tươi', 'Hành ngò'],
            steps: ['Gọt bí cắt miếng vừa ăn', 'Xào thơm tôm rồi thêm nước đun sôi', 'Cho bí vào nấu mềm và nêm gia vị'],
          },
        },
        io,
      );
      assert.strictEqual(recipePost.category, 'RECIPE');
      assert.strictEqual(recipePost.recipe.ingredients.length, 3);

      // Socket fan-out for FRIENDS must ONLY reach user_a and accepted friend user_b (NOT stranger or blocked)
      const createdEmits = io.emissions.filter((e) => e.event === 'social:post_created');
      assert.strictEqual(createdEmits.length, 1);
      assert.ok(createdEmits[0].targets.includes('user:user_b'));
      assert.ok(!createdEmits[0].targets.includes('user:user_stranger'));
      assert.ok(!createdEmits[0].targets.includes('user:user_blocked'));

      const musicPost = await socialService.createPost(
        'user_a',
        {
          category: 'MUSIC',
          visibility: 'COMMUNITY',
          content: 'Nghe nhạc chill thư giãn buổi tối',
          music: {
            title: 'Lofi Chill Sài Gòn',
            artist: 'SafeSolo Radio',
            sourceUrl: 'https://youtu.be/dQw4w9WgXcQ',
            provider: 'YOUTUBE',
          },
        },
        io,
      );
      assert.strictEqual(musicPost.category, 'MUSIC');

      // COMMUNITY socket fan-out must reach stranger, NEVER blocked user!
      const commEmit = io.emissions[io.emissions.length - 1];
      assert.ok(commEmit.targets.includes('user:user_stranger'));
      assert.ok(!commEmit.targets.includes('user:user_blocked'));

      await socialService.createPost('user_a', {
        category: 'NEWS',
        visibility: 'COMMUNITY',
        content: 'Mẹo sơ cứu bỏng nước sôi chuẩn y khoa',
        news: {
          url: 'https://vnexpress.net/suc-khoe',
          headline: 'Hướng dẫn sơ cứu bỏng đúng cách tại nhà',
          sourceName: 'VnExpress',
        },
      });
    });

    await test('7. listFeed enforces Friend/Community visibility, BLOCKED exclusion & category/search filters', async () => {
      // Friend sees FRIENDS recipe post
      const friendFeed = await socialService.listFeed('user_b', { scope: 'FRIENDS' });
      assert.ok(friendFeed.items.some((p) => p.category === 'RECIPE'));

      // Stranger does NOT see FRIENDS recipe post, but DOES see COMMUNITY posts
      const strangerFriendsFeed = await socialService.listFeed('user_stranger', { scope: 'FRIENDS' });
      assert.strictEqual(strangerFriendsFeed.items.length, 0);

      const strangerCommFeed = await socialService.listFeed('user_stranger', { scope: 'COMMUNITY' });
      assert.ok(strangerCommFeed.items.some((p) => p.category === 'MUSIC'));
      assert.ok(!strangerCommFeed.items.some((p) => p.category === 'RECIPE'));

      // Blocked user sees ZERO posts from user_a even in COMMUNITY scope
      const blockedFeed = await socialService.listFeed('user_blocked', { scope: 'COMMUNITY' });
      assert.strictEqual(blockedFeed.items.length, 0);

      // Category & search query filter
      const recipeOnly = await socialService.listFeed('user_b', {
        scope: 'FRIENDS',
        category: 'RECIPE',
        q: 'bí đỏ',
      });
      assert.strictEqual(recipeOnly.items.length, 1);
      assert.strictEqual(recipeOnly.items[0].recipe.dishName, 'Canh bí đỏ nấu tôm');
    });

    await test('8. Reactions, Comments, Bookmarks, 3-Report Auto-Hide & Author-only Delete work cleanly', async () => {
      const feed = await socialService.listFeed('user_b', { scope: 'FRIENDS', category: 'RECIPE' });
      const postId = feed.items[0].id;

      // Reaction YUMMY toggle on & switch to HEART
      const reacted = await socialService.toggleReaction('user_b', postId, 'YUMMY');
      assert.strictEqual(reacted.myReaction, 'YUMMY');
      assert.strictEqual(reacted.reactionsCount, 1);

      const switched = await socialService.toggleReaction('user_b', postId, 'HEART');
      assert.strictEqual(switched.myReaction, 'HEART');
      assert.strictEqual(switched.reactionsCount, 1);

      // Comment
      const { post: commented, comment } = await socialService.addComment(
        'user_b',
        postId,
        'Ngon quá, tối nay mình nấu thử liền!',
      );
      assert.strictEqual(commented.commentsCount, 1);
      assert.strictEqual(comment.userName, 'Lan Anh');

      // Bookmark & saved filter
      const bookmarked = await socialService.toggleBookmark('user_b', postId);
      assert.strictEqual(bookmarked.isBookmarked, true);
      const savedFeed = await socialService.listFeed('user_b', { bookmarkedOnly: true });
      assert.strictEqual(savedFeed.items.length, 1);

      // Non-author cannot delete
      await assert.rejects(
        () => socialService.deletePost('user_b', postId),
        /không có quyền xóa/i,
      );

      // 3 unique reports auto-hide post
      seedUser('rep1', 'Reporter 1');
      seedUser('rep2', 'Reporter 2');
      seedUser('rep3', 'Reporter 3');
      await socialService.reportPost('rep1', postId, 'spam');
      await socialService.reportPost('rep2', postId, 'spam');
      const rep3 = await socialService.reportPost('rep3', postId, 'spam');
      assert.strictEqual(rep3.isHidden, true);

      // Author can still delete
      const del = await socialService.deletePost('user_a', postId);
      assert.strictEqual(del.deleted, true);
    });

    console.log(`\nALL NHÓM 46 BACKEND CHECKS PASSED (${passed}/${passed})`);
  } finally {
    restoreStubs();
  }
}

runTests().catch((err) => {
  console.error(err);
  process.exit(1);
});
