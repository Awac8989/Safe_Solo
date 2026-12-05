const SocialPost = require('../models/SocialPost');
const FriendConnection = require('../models/FriendConnection');
const User = require('../models/User');
const { AppError } = require('../lib/errors');

const VALID_CATEGORIES = new Set(['STATUS', 'PHOTO', 'VIDEO', 'MUSIC', 'RECIPE', 'NEWS']);
const VALID_VISIBILITIES = new Set(['FRIENDS', 'FAMILY', 'COMMUNITY']);
const VALID_REACTIONS = new Set(['HEART', 'HUG', 'YUMMY', 'MUSIC', 'USEFUL', 'CLAP']);
const AUTO_HIDE_REPORT_THRESHOLD = 3;

function sanitizeTags(rawTags) {
  if (!Array.isArray(rawTags)) return [];
  return [...new Set(
    rawTags
      .map((t) => String(t || '').trim().replace(/^#+/, '').slice(0, 32))
      .filter(Boolean),
  )].slice(0, 10);
}

function sanitizeStringList(rawList, maxItems = 30, maxLen = 280) {
  if (!Array.isArray(rawList)) return [];
  return rawList
    .map((item) => String(item || '').trim().slice(0, maxLen))
    .filter(Boolean)
    .slice(0, maxItems);
}

class SocialService {
  async resolveSocialGraph(userId) {
    const cleanId = String(userId || '').trim();
    if (!cleanId) {
      return {
        friendIds: new Set(),
        familyIds: new Set(),
        blockedIds: new Set(),
      };
    }

    const [conns, viewerDoc] = await Promise.all([
      FriendConnection.find({
        $or: [{ requesterId: cleanId }, { recipientId: cleanId }],
        status: { $in: ['ACCEPTED', 'BLOCKED'] },
      }).lean(),
      User.findById(cleanId).select('_id blockedHeroIds').lean().catch(() => null),
    ]);

    const friendIds = new Set();
    const familyIds = new Set();
    const blockedIds = new Set(
      Array.isArray(viewerDoc?.blockedHeroIds)
        ? viewerDoc.blockedHeroIds.map((id) => String(id))
        : [],
    );

    for (const c of conns) {
      const otherId = String(c.requesterId === cleanId ? c.recipientId : c.requesterId);
      if (!otherId || otherId === cleanId) continue;
      if (c.status === 'BLOCKED') {
        blockedIds.add(otherId);
      } else if (c.status === 'ACCEPTED') {
        friendIds.add(otherId);
        if (c.relationshipType === 'GUARDIAN_SOS') {
          familyIds.add(otherId);
        }
      }
    }

    // Exclude users who blocked the viewer via User.blockedHeroIds
    const blockers = await User.find({ blockedHeroIds: cleanId }).select('_id').lean().catch(() => []);
    for (const b of blockers) {
      blockedIds.add(String(b._id));
    }

    // Remove any blocked ID from friend/family sets
    for (const bid of blockedIds) {
      friendIds.delete(bid);
      familyIds.delete(bid);
    }

    return { friendIds, familyIds, blockedIds };
  }

  formatPostForViewer(doc, viewerId, blockedIds = new Set()) {
    const post = doc.toObject ? doc.toObject() : doc;
    const cleanViewer = String(viewerId || '').trim();
    const reactions = Array.isArray(post.reactions) ? post.reactions : [];
    const comments = (Array.isArray(post.comments) ? post.comments : []).filter(
      (c) => !blockedIds.has(String(c.userId)),
    );
    const bookmarkedBy = Array.isArray(post.bookmarkedBy) ? post.bookmarkedBy : [];

    const reactionCounts = {};
    let myReaction = null;
    for (const r of reactions) {
      if (blockedIds.has(String(r.userId))) continue;
      const type = String(r.type || 'HEART').toUpperCase();
      reactionCounts[type] = (reactionCounts[type] || 0) + 1;
      if (String(r.userId) === cleanViewer) {
        myReaction = type;
      }
    }

    return {
      ...post,
      id: String(post._id),
      isMine: String(post.authorId) === cleanViewer,
      myReaction,
      reactionCounts,
      reactionsCount: Object.values(reactionCounts).reduce((a, b) => a + b, 0),
      commentsCount: comments.length,
      comments: comments.slice(-30).map((c) => ({
        ...c,
        id: String(c._id || ''),
      })),
      isBookmarked: cleanViewer ? bookmarkedBy.includes(cleanViewer) : false,
      bookmarksCount: bookmarkedBy.length,
      reports: undefined,
      bookmarkedBy: undefined,
    };
  }

  async emitScopedSocialEvent(io, postDoc, eventName, payload) {
    if (!io || !postDoc) return;
    try {
      const authorId = String(postDoc.authorId);
      const { friendIds, familyIds, blockedIds } = await this.resolveSocialGraph(authorId);
      const vis = String(postDoc.visibility || 'FRIENDS').toUpperCase();

      if (vis === 'COMMUNITY') {
        const roomsMap = io.sockets?.adapter?.rooms;
        if (!roomsMap) return;
        const targets = [];
        for (const [roomName, sockets] of roomsMap.entries()) {
          if (typeof roomName === 'string' && roomName.startsWith('user:') && sockets && sockets.size > 0) {
            const uid = roomName.slice(5);
            if (!blockedIds.has(uid)) {
              targets.push(roomName);
            }
          }
        }
        if (targets.length > 0) {
          let emitter = io.to(targets[0]);
          for (let i = 1; i < targets.length; i += 1) {
            emitter = emitter.to(targets[i]);
          }
          emitter.emit(eventName, payload);
        }
        return;
      }

      const recipientIds = new Set([authorId]);
      const sourceSet = vis === 'FAMILY' && familyIds.size > 0 ? familyIds : friendIds;
      for (const fid of sourceSet) {
        if (!blockedIds.has(fid)) {
          recipientIds.add(fid);
        }
      }
      const list = [...recipientIds];
      if (list.length > 0) {
        let emitter = io.to(`user:${list[0]}`);
        for (let i = 1; i < list.length; i += 1) {
          emitter = emitter.to(`user:${list[i]}`);
        }
        emitter.emit(eventName, payload);
      }
    } catch (err) {
      console.warn('[socialService.emitScopedSocialEvent] Error:', err.message);
    }
  }

  async listFeed(
    viewerId,
    { scope = 'FRIENDS', category = '', bookmarkedOnly = false, q = '', cursor = '', limit = 20 } = {},
  ) {
    const cleanViewer = String(viewerId || '').trim();
    const cleanScope = String(scope || 'FRIENDS').trim().toUpperCase();
    const cleanCategory = String(category || '').trim().toUpperCase();
    const safeLimit = Math.max(1, Math.min(50, Number(limit || 20)));
    const { friendIds, familyIds, blockedIds } = await this.resolveSocialGraph(cleanViewer);

    const allowedFriends = [...friendIds];
    const allowedFamily = familyIds.size > 0 ? [...familyIds] : allowedFriends;
    const blockedArray = [...blockedIds];

    const filter = { isHidden: { $ne: true } };

    if (bookmarkedOnly) {
      filter.bookmarkedBy = cleanViewer;
      if (blockedArray.length > 0) {
        filter.authorId = { $nin: blockedArray };
      }
    } else if (cleanScope === 'COMMUNITY') {
      filter.$or = [
        { visibility: 'COMMUNITY' },
        { authorId: cleanViewer },
        ...(allowedFriends.length > 0
          ? [{ authorId: { $in: allowedFriends }, visibility: { $in: ['FRIENDS', 'FAMILY'] } }]
          : []),
      ];
      if (blockedArray.length > 0) {
        filter.authorId = { $nin: blockedArray };
      }
    } else if (cleanScope === 'FAMILY') {
      const familyAuthors = [cleanViewer, ...allowedFamily];
      filter.authorId = { $in: familyAuthors };
    } else {
      // Default FRIENDS scope: own posts + accepted friends' posts
      const circleAuthors = [cleanViewer, ...allowedFriends];
      filter.authorId = { $in: circleAuthors };
    }

    if (cleanCategory && cleanCategory !== 'ALL' && VALID_CATEGORIES.has(cleanCategory)) {
      filter.category = cleanCategory;
    }

    if (cursor) {
      const cursorDate = new Date(cursor);
      if (!Number.isNaN(cursorDate.getTime())) {
        filter.createdAt = { $lt: cursorDate };
      }
    }

    const cleanQ = String(q || '').trim();
    if (cleanQ) {
      const escaped = cleanQ.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
      const regex = new RegExp(escaped, 'i');
      filter.$and = [
        ...(filter.$and || []),
        {
          $or: [
            { title: regex },
            { content: regex },
            { tags: regex },
            { authorName: regex },
            { 'recipe.dishName': regex },
            { 'music.title': regex },
            { 'music.artist': regex },
            { 'news.headline': regex },
          ],
        },
      ];
    }

    const docs = await SocialPost.find(filter)
      .sort({ createdAt: -1 })
      .limit(safeLimit + 1)
      .lean();

    const hasMore = docs.length > safeLimit;
    const slice = hasMore ? docs.slice(0, safeLimit) : docs;
    const items = slice.map((d) => this.formatPostForViewer(d, cleanViewer, blockedIds));
    const nextCursor = hasMore && slice.length > 0
      ? new Date(slice[slice.length - 1].createdAt).toISOString()
      : null;

    return {
      items,
      hasMore,
      nextCursor,
    };
  }

  async assertCanViewPost(viewerId, postDoc) {
    if (!postDoc || postDoc.isHidden) {
      throw new AppError('Bài viết không tồn tại hoặc đã bị ẩn.', 404);
    }
    const cleanViewer = String(viewerId || '').trim();
    if (String(postDoc.authorId) === cleanViewer) {
      return { blockedIds: new Set() };
    }
    const { friendIds, blockedIds } = await this.resolveSocialGraph(cleanViewer);
    if (blockedIds.has(String(postDoc.authorId))) {
      throw new AppError('Không có quyền xem bài viết này.', 403);
    }
    const vis = String(postDoc.visibility || 'FRIENDS').toUpperCase();
    if (vis !== 'COMMUNITY' && !friendIds.has(String(postDoc.authorId))) {
      throw new AppError('Chỉ bạn bè trong vòng an toàn mới có thể tương tác bài viết này.', 403);
    }
    return { blockedIds };
  }

  async createPost(userId, body = {}, io = null) {
    const cleanUserId = String(userId || '').trim();
    const author = await User.findById(cleanUserId).lean();
    if (!author) {
      throw new AppError('Người dùng không tồn tại.', 404);
    }

    const category = String(body.category || 'STATUS').trim().toUpperCase();
    if (!VALID_CATEGORIES.has(category)) {
      throw new AppError('Loại bài viết không hợp lệ.', 400);
    }
    const visibility = String(body.visibility || 'FRIENDS').trim().toUpperCase();
    if (!VALID_VISIBILITIES.has(visibility)) {
      throw new AppError('Phạm vi hiển thị không hợp lệ.', 400);
    }

    const title = String(body.title || '').trim().slice(0, 200);
    const content = String(body.content || '').trim().slice(0, 3000);
    const mood = String(body.mood || '').trim().slice(0, 60);
    const tags = sanitizeTags(body.tags);

    const media = Array.isArray(body.media)
      ? body.media
          .filter((m) => m && m.url && ['IMAGE', 'VIDEO', 'AUDIO'].includes(String(m.type || '').toUpperCase()))
          .slice(0, 4)
          .map((m) => ({
            type: String(m.type).toUpperCase(),
            url: String(m.url).trim(),
            thumbnailUrl: m.thumbnailUrl ? String(m.thumbnailUrl).trim() : null,
            mimeType: String(m.mimeType || '').trim(),
            durationSec: Math.max(0, Number(m.durationSec || 0)),
            width: Math.max(0, Number(m.width || 0)),
            height: Math.max(0, Number(m.height || 0)),
            sizeBytes: Math.max(0, Number(m.sizeBytes || 0)),
          }))
      : [];

    const musicInput = body.music && typeof body.music === 'object' ? body.music : null;
    const recipeInput = body.recipe && typeof body.recipe === 'object' ? body.recipe : null;
    const newsInput = body.news && typeof body.news === 'object' ? body.news : null;
    const badgeInput = body.safetyBadge && typeof body.safetyBadge === 'object' ? body.safetyBadge : null;

    const hasMeaningfulBody =
      Boolean(title) ||
      Boolean(content) ||
      media.length > 0 ||
      Boolean(musicInput?.title || musicInput?.sourceUrl || musicInput?.audioUrl) ||
      Boolean(recipeInput?.dishName) ||
      Boolean(newsInput?.url || newsInput?.headline);

    if (!hasMeaningfulBody) {
      throw new AppError('Vui lòng nhập nội dung hoặc đính kèm ảnh/video/nhạc/công thức/tin tức.', 400);
    }

    const doc = await SocialPost.create({
      authorId: cleanUserId,
      authorName: author.fullName || author.phoneNumber || 'Thành viên SafeSolo',
      authorAvatar: author.avatar || null,
      authorRole: author.role || 'USER',
      authorStatus: author.currentStatus || 'SAFE',
      category,
      visibility,
      title,
      content,
      mood,
      tags,
      media,
      music: musicInput
        ? {
            title: String(musicInput.title || '').trim().slice(0, 180),
            artist: String(musicInput.artist || '').trim().slice(0, 120),
            coverUrl: String(musicInput.coverUrl || '').trim(),
            sourceUrl: String(musicInput.sourceUrl || '').trim(),
            audioUrl: String(musicInput.audioUrl || '').trim(),
            provider: String(musicInput.provider || 'LINK').trim().toUpperCase().slice(0, 24),
            durationSec: Math.max(0, Number(musicInput.durationSec || 0)),
          }
        : undefined,
      recipe: recipeInput
        ? {
            dishName: String(recipeInput.dishName || title || '').trim().slice(0, 160),
            prepMinutes: Math.max(0, Number(recipeInput.prepMinutes || 0)),
            cookMinutes: Math.max(0, Number(recipeInput.cookMinutes || 0)),
            servings: Math.max(1, Math.min(30, Number(recipeInput.servings || 1))),
            difficulty: ['EASY', 'MEDIUM', 'HARD'].includes(String(recipeInput.difficulty || 'EASY').toUpperCase())
              ? String(recipeInput.difficulty).toUpperCase()
              : 'EASY',
            ingredients: sanitizeStringList(recipeInput.ingredients, 30, 160),
            steps: sanitizeStringList(recipeInput.steps, 25, 500),
            nutritionNote: String(recipeInput.nutritionNote || '').trim().slice(0, 300),
          }
        : undefined,
      news: newsInput
        ? {
            url: String(newsInput.url || '').trim(),
            headline: String(newsInput.headline || title || '').trim().slice(0, 220),
            summary: String(newsInput.summary || '').trim().slice(0, 600),
            sourceName: String(newsInput.sourceName || '').trim().slice(0, 80),
            imageUrl: String(newsInput.imageUrl || '').trim(),
            publishedAt: String(newsInput.publishedAt || '').trim(),
          }
        : undefined,
      safetyBadge: badgeInput
        ? {
            type: String(badgeInput.type || '').trim().slice(0, 40),
            label: String(badgeInput.label || '').trim().slice(0, 80),
          }
        : undefined,
    });

    const formatted = this.formatPostForViewer(doc, cleanUserId);
    await this.emitScopedSocialEvent(io, doc, 'social:post_created', {
      post: formatted,
    });
    return formatted;
  }

  async toggleReaction(userId, postId, reactionType = 'HEART', io = null) {
    const cleanUserId = String(userId || '').trim();
    const cleanType = String(reactionType || 'HEART').trim().toUpperCase();
    if (!VALID_REACTIONS.has(cleanType)) {
      throw new AppError('Biểu cảm không hợp lệ.', 400);
    }

    const post = await SocialPost.findById(postId);
    const { blockedIds } = await this.assertCanViewPost(cleanUserId, post);
    const user = await User.findById(cleanUserId).select('fullName').lean();

    const existingIdx = (post.reactions || []).findIndex(
      (r) => String(r.userId) === cleanUserId,
    );
    if (existingIdx !== -1) {
      if (String(post.reactions[existingIdx].type).toUpperCase() === cleanType) {
        post.reactions.splice(existingIdx, 1);
      } else {
        post.reactions[existingIdx].type = cleanType;
        post.reactions[existingIdx].createdAt = new Date();
      }
    } else {
      post.reactions.push({
        userId: cleanUserId,
        userName: user?.fullName || 'Thành viên SafeSolo',
        type: cleanType,
        createdAt: new Date(),
      });
    }

    await post.save();
    const formatted = this.formatPostForViewer(post, cleanUserId, blockedIds);
    await this.emitScopedSocialEvent(io, post, 'social:post_reacted', {
      postId: String(post._id),
      reactionCounts: formatted.reactionCounts,
      reactionsCount: formatted.reactionsCount,
      actorId: cleanUserId,
      myReaction: formatted.myReaction,
    });
    return formatted;
  }

  async addComment(userId, postId, content, io = null) {
    const cleanUserId = String(userId || '').trim();
    const cleanContent = String(content || '').trim().slice(0, 600);
    if (!cleanContent) {
      throw new AppError('Vui lòng nhập nội dung bình luận.', 400);
    }

    const post = await SocialPost.findById(postId);
    const { blockedIds } = await this.assertCanViewPost(cleanUserId, post);
    const user = await User.findById(cleanUserId).select('fullName avatar').lean();

    post.comments.push({
      userId: cleanUserId,
      userName: user?.fullName || 'Thành viên SafeSolo',
      userAvatar: user?.avatar || null,
      content: cleanContent,
      createdAt: new Date(),
    });
    await post.save();

    const createdComment = post.comments[post.comments.length - 1];
    const formatted = this.formatPostForViewer(post, cleanUserId, blockedIds);
    const commentPayload = {
      id: String(createdComment._id),
      userId: createdComment.userId,
      userName: createdComment.userName,
      userAvatar: createdComment.userAvatar,
      content: createdComment.content,
      createdAt: createdComment.createdAt,
    };

    await this.emitScopedSocialEvent(io, post, 'social:comment_added', {
      postId: String(post._id),
      comment: commentPayload,
      commentsCount: formatted.commentsCount,
    });
    return { post: formatted, comment: commentPayload };
  }

  async toggleBookmark(userId, postId) {
    const cleanUserId = String(userId || '').trim();
    const post = await SocialPost.findById(postId);
    const { blockedIds } = await this.assertCanViewPost(cleanUserId, post);

    const idx = (post.bookmarkedBy || []).indexOf(cleanUserId);
    if (idx !== -1) {
      post.bookmarkedBy.splice(idx, 1);
    } else {
      post.bookmarkedBy.push(cleanUserId);
    }
    await post.save();
    return this.formatPostForViewer(post, cleanUserId, blockedIds);
  }

  async deletePost(userId, postId, io = null) {
    const cleanUserId = String(userId || '').trim();
    const post = await SocialPost.findById(postId);
    if (!post) {
      throw new AppError('Bài viết không tồn tại.', 404);
    }
    const actor = await User.findById(cleanUserId).select('role').lean();
    if (String(post.authorId) !== cleanUserId && actor?.role !== 'admin') {
      throw new AppError('Bạn không có quyền xóa bài viết này.', 403);
    }
    await SocialPost.deleteOne({ _id: post._id });
    await this.emitScopedSocialEvent(io, post, 'social:post_deleted', {
      postId: String(post._id),
    });
    return { deleted: true, postId: String(post._id) };
  }

  async reportPost(userId, postId, reason = 'Nội dung không phù hợp') {
    const cleanUserId = String(userId || '').trim();
    const post = await SocialPost.findById(postId);
    if (!post) {
      throw new AppError('Bài viết không tồn tại.', 404);
    }
    const alreadyReported = (post.reports || []).some(
      (r) => String(r.userId) === cleanUserId,
    );
    if (!alreadyReported) {
      post.reports.push({
        userId: cleanUserId,
        reason: String(reason || 'Nội dung không phù hợp').trim().slice(0, 300),
        createdAt: new Date(),
      });
    }
    if (post.reports.length >= AUTO_HIDE_REPORT_THRESHOLD) {
      post.isHidden = true;
    }
    await post.save();
    return {
      reported: true,
      reportCount: post.reports.length,
      isHidden: Boolean(post.isHidden),
    };
  }
}

module.exports = new SocialService();
