const crypto = require('crypto');
const User = require('../models/User');
const FriendConnection = require('../models/FriendConnection');
const GuardianRelationship = require('../models/GuardianRelationship');
const chatService = require('./chatService');
const { AppError } = require('../lib/errors');
const {
  decryptUserSensitivePayload,
  buildEncryptedUserSensitiveUpdate,
} = require('../lib/userSensitiveCodec');
const { normalizeVnPhoneCanonical } = require('./guardianResolverService');

const QR_SECRET = process.env.JWT_SECRET || 'safesolo-dev-secret';
const ALLOWED_RELATION_TYPES = new Set(['GUARDIAN_SOS', 'CLOSE_FRIEND', 'NEIGHBOR']);
const SAFE_ID_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

function buildPairKey(idA, idB) {
  return [String(idA).trim(), String(idB).trim()].sort().join('::');
}

function normalizePhoneVariants(raw) {
  const digits = String(raw || '').replace(/\D/g, '');
  if (!digits) return [];
  const variants = new Set([digits]);
  if (digits.startsWith('84') && digits.length >= 10) {
    variants.add(`0${digits.slice(2)}`);
    variants.add(`+${digits}`);
  } else if (digits.startsWith('0') && digits.length >= 9) {
    variants.add(`84${digits.slice(1)}`);
    variants.add(`+84${digits.slice(1)}`);
  }
  return [...variants];
}

function generateRandomCode(len = 6) {
  let out = '';
  const bytes = crypto.randomBytes(len);
  for (let i = 0; i < len; i += 1) {
    out += SAFE_ID_ALPHABET[bytes[i] % SAFE_ID_ALPHABET.length];
  }
  return out;
}

function signQrToken(userId, safeId, ttlSeconds = 600) {
  const exp = Math.floor(Date.now() / 1000) + ttlSeconds;
  const payload = `${userId}:${safeId}:${exp}`;
  const sig = crypto
    .createHmac('sha256', QR_SECRET)
    .update(payload)
    .digest('hex')
    .slice(0, 16);
  return `${exp}.${sig}`;
}

function verifyQrToken(token, userId, safeId) {
  if (!token || !userId || !safeId) return false;
  const parts = String(token).trim().split('.');
  if (parts.length !== 2) return false;
  const exp = Number(parts[0]);
  if (!Number.isFinite(exp) || exp < Math.floor(Date.now() / 1000)) return false;
  const expectedSig = crypto
    .createHmac('sha256', QR_SECRET)
    .update(`${userId}:${safeId}:${exp}`)
    .digest('hex')
    .slice(0, 16);
  return parts[1] === expectedSig;
}

const ADMIN_DIRECT_ROLES = new Set(['admin', 'superadmin']);

function isAdminRole(role) {
  return ADMIN_DIRECT_ROLES.has(String(role || '').trim().toLowerCase());
}

function escapeRegexLiteral(str) {
  return String(str || '').replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

async function findUsersByIdsSafe(ids) {
  const cleanIds = [...new Set((ids || []).map((id) => String(id || '').trim()).filter(Boolean))];
  if (cleanIds.length === 0) return [];
  try {
    const query = User.find({ _id: { $in: cleanIds } });
    if (query && typeof query.select === 'function') {
      const selected = query.select('_id role isActive');
      if (selected && typeof selected.lean === 'function') {
        return (await selected.lean()) || [];
      }
      return (await selected) || [];
    }
    if (query && typeof query.lean === 'function') {
      return (await query.lean()) || [];
    }
    return (await query) || [];
  } catch (_) {
    return [];
  }
}

function parseLookupInput(rawQuery) {
  const raw = String(rawQuery || '').trim();
  if (!raw) return { safeId: '', phone: '', email: '', userId: '', qrToken: '' };

  // Handle URI format: safesolo://connect?id=SS-843958&t=...
  if (raw.includes('://') || raw.includes('connect?')) {
    try {
      const normalized = raw.startsWith('safesolo://')
        ? raw.replace('safesolo://', 'https://safesolo.local/')
        : raw.startsWith('http')
          ? raw
          : `https://safesolo.local/${raw}`;
      const parsed = new URL(normalized);
      const idParam = (parsed.searchParams.get('id') || parsed.searchParams.get('safeId') || '').trim();
      const uidParam = (parsed.searchParams.get('uid') || '').trim();
      const tokenParam = (parsed.searchParams.get('t') || parsed.searchParams.get('token') || '').trim();
      const upper = idParam.toUpperCase();
      return {
        safeId: upper.startsWith('SS-') ? upper : (upper ? `SS-${upper}` : ''),
        phone: '',
        email: '',
        userId: uidParam,
        qrToken: tokenParam,
      };
    } catch (_) {
      // Fallback to raw parsing below
    }
  }

  const upper = raw.toUpperCase().replace(/\s+/g, '');
  if (/^SS-?[A-Z0-9]{6}$/.test(upper)) {
    const clean = upper.startsWith('SS-') ? upper : `SS-${upper.slice(2)}`;
    return { safeId: clean, phone: '', email: '', userId: '', qrToken: '' };
  }

  // UUID check
  if (/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(raw)) {
    return { safeId: '', phone: '', email: '', userId: raw, qrToken: '' };
  }

  // Email lookup (e.g. minhquandoan66@gmail.com)
  if (raw.includes('@') && !raw.includes('://')) {
    return { safeId: '', phone: '', email: raw.toLowerCase(), userId: '', qrToken: '' };
  }

  // Treat as phone number
  return { safeId: '', phone: raw, email: '', userId: '', qrToken: '' };
}

function isUserSleeping(userDoc) {
  if (!userDoc?.sleepModeUntil) return false;
  return new Date(userDoc.sleepModeUntil).getTime() > Date.now();
}

function relationshipLabel(type) {
  switch (type) {
    case 'GUARDIAN_SOS':
      return 'Người bảo hộ SOS';
    case 'NEIGHBOR':
      return 'Hàng xóm / Cùng khu trọ';
    default:
      return 'Bạn thân / Đồng hành';
  }
}

class FriendService {
  async ensureSafeId(userOrId) {
    const user = typeof userOrId === 'string'
      ? await User.findById(userOrId)
      : userOrId;
    if (!user) throw new AppError('User not found', 404);
    if (user.safeId && /^SS-[A-Z0-9]{6}$/.test(user.safeId)) {
      return user.safeId;
    }

    const digits = String(user.phoneNumber || '').replace(/\D/g, '');
    const candidates = [];
    if (digits.length >= 6) {
      candidates.push(`SS-${digits.slice(-6)}`);
    }
    for (let i = 0; i < 8; i += 1) {
      candidates.push(`SS-${generateRandomCode(6)}`);
    }

    for (const candidate of candidates) {
      const exists = await User.findOne({ safeId: candidate, _id: { $ne: user._id } }).lean();
      if (!exists) {
        user.safeId = candidate;
        await user.save();
        return candidate;
      }
    }

    const fallback = `SS-${crypto.randomBytes(3).toString('hex').toUpperCase()}`;
    user.safeId = fallback;
    await user.save();
    return fallback;
  }

  async getMeCard(userId) {
    const user = await User.findById(userId);
    if (!user) throw new AppError('User not found', 404);
    const safeId = await this.ensureSafeId(user);
    const qrToken = signQrToken(String(user._id), safeId, 600);
    const qrPayload = `safesolo://connect?id=${encodeURIComponent(safeId)}&t=${encodeURIComponent(qrToken)}`;

    const [friendCount, pendingCount] = await Promise.all([
      FriendConnection.countDocuments({
        status: 'ACCEPTED',
        $or: [{ requesterId: String(user._id) }, { recipientId: String(user._id) }],
      }),
      FriendConnection.countDocuments({
        status: 'PENDING',
        recipientId: String(user._id),
      }),
    ]);

    return {
      userId: String(user._id),
      safeId,
      fullName: user.fullName || 'Người dùng SafeSolo',
      phoneNumber: user.phoneNumber || '',
      avatar: user.avatar || null,
      isHero: Boolean(user.isHero || user.role === 'hero'),
      qrToken,
      qrPayload,
      friendCount,
      pendingCount,
    };
  }

  async lookupUser(currentUserId, rawQuery, io = null) {
    const parsed = parseLookupInput(rawQuery);
    let target = null;

    if (parsed.safeId) {
      target = await User.findOne({ safeId: parsed.safeId });
      // Lazy-assign safeId check if query matches last 6 digits of an existing user's phone
      if (!target) {
        const suffix = parsed.safeId.slice(3);
        if (/^\d{6}$/.test(suffix)) {
          target = await User.findOne({ phoneNumber: new RegExp(`${suffix}$`) });
        }
      }
    } else if (parsed.userId) {
      target = await User.findById(parsed.userId);
    } else if (parsed.email) {
      target = await User.findOne({ email: parsed.email });
      if (!target) {
        target = await User.findOne({
          email: new RegExp(`^${escapeRegexLiteral(parsed.email)}$`, 'i'),
        });
      }
    } else if (parsed.phone) {
      const variants = normalizePhoneVariants(parsed.phone);
      target = await User.findOne({
        $or: [
          { phoneNumber: { $in: variants } },
          { safeId: parsed.phone.toUpperCase() },
        ],
      });
    }

    if (!target) {
      throw new AppError('Không tìm thấy tài khoản SafeSolo tương ứng với mã QR / SafeID / SĐT / Email này', 404);
    }

    const targetId = String(target._id);
    const targetSafeId = await this.ensureSafeId(target);
    const qrVerified = parsed.qrToken
      ? verifyQrToken(parsed.qrToken, targetId, targetSafeId)
      : false;

    const onlineSet = chatService.getOnlineUserIdSet(io);
    const pairKey = buildPairKey(currentUserId, targetId);
    const conn = targetId !== String(currentUserId)
      ? await FriendConnection.findOne({ pairKey }).lean()
      : null;

    let relationStatus = targetId === String(currentUserId) ? 'SELF' : 'NONE';
    if (conn) {
      if (conn.status === 'ACCEPTED') {
        relationStatus = 'ACCEPTED';
      } else if (conn.status === 'PENDING') {
        relationStatus = conn.requesterId === String(currentUserId)
          ? 'PENDING_OUTGOING'
          : 'PENDING_INCOMING';
      } else {
        relationStatus = conn.status;
      }
    }

    const isAdminDirect =
      relationStatus !== 'SELF' &&
      relationStatus !== 'BLOCKED' &&
      (await this.hasAdminDirectPrivilege(currentUserId, targetId));
    const canDirectCommunicate = Boolean(relationStatus === 'ACCEPTED' || isAdminDirect);

    return {
      user: {
        id: targetId,
        safeId: targetSafeId,
        fullName: target.fullName || target.phoneNumber || target.email || 'Người dùng SafeSolo',
        phoneNumber: target.phoneNumber || '',
        email: target.email || '',
        avatar: target.avatar || null,
        role: target.role || 'user',
        isHero: Boolean(target.isHero || target.role === 'hero'),
        isOnline: onlineSet.has(targetId),
        isSleeping: isUserSleeping(target),
        sleepModeUntil: target.sleepModeUntil || null,
        currentStatus: target.currentStatus || 'SAFE',
      },
      relationStatus,
      isAdminDirect,
      canDirectCommunicate,
      connectionId: conn ? String(conn._id) : null,
      relationshipType: conn?.relationshipType || 'CLOSE_FRIEND',
      qrVerified,
      qrToken: qrVerified ? parsed.qrToken : null,
    };
  }

  async syncGuardianEmergencyContact(ownerUserId, peerUser) {
    if (!ownerUserId || !peerUser) return;
    if (!peerUser.phoneNumber && !peerUser.email) return;
    try {
      const owner = await User.findById(ownerUserId);
      if (!owner) return;
      const sensitive = decryptUserSensitivePayload(owner.toObject());
      const contacts = Array.isArray(sensitive.emergencyContacts)
        ? [...sensitive.emergencyContacts]
        : [];
      const peerDigits = String(peerUser.phoneNumber || '').replace(/\D/g, '');
      const peerId = String(peerUser._id || '');
      const existingIdx = contacts.findIndex(
        (c) =>
          (peerId && c?.userId && String(c.userId) === peerId) ||
          (peerDigits && String(c?.phone || '').replace(/\D/g, '') === peerDigits),
      );
      if (existingIdx === -1) {
        contacts.push({
          name: peerUser.fullName || 'Người bảo hộ SafeSolo',
          phone: peerUser.phoneNumber || peerUser.email || '',
          relation: 'Người bảo hộ SOS (SafeSolo)',
          email: String(peerUser.email || '').trim().toLowerCase(),
          userId: peerId || null,
          telegramChatId: peerUser.telegramChatId || null,
          verificationStatus: 'VERIFIED',
          verifiedAt: new Date(),
        });
      } else {
        contacts[existingIdx] = {
          ...contacts[existingIdx],
          name: contacts[existingIdx].name || peerUser.fullName || 'Người bảo hộ SafeSolo',
          phone: contacts[existingIdx].phone || peerUser.phoneNumber || '',
          email: String(peerUser.email || contacts[existingIdx].email || '').trim().toLowerCase(),
          userId: peerId || contacts[existingIdx].userId || null,
          telegramChatId: peerUser.telegramChatId || contacts[existingIdx].telegramChatId || null,
          verificationStatus: 'VERIFIED',
          verifiedAt: contacts[existingIdx].verifiedAt || new Date(),
        };
      }
      const encrypted = buildEncryptedUserSensitiveUpdate(String(owner._id), {
        ...sensitive,
        emergencyContacts: contacts,
      });
      owner.encryptedSensitive = encrypted.encryptedSensitive;
      owner.encryptionVersion = encrypted.encryptionVersion;
      owner.encryptedAt = encrypted.encryptedAt;
      owner.emergencyContacts = [];
      owner.emergencyContactPhones = encrypted.emergencyContactPhones;
      await owner.save();
    } catch (err) {
      console.warn('[friendService.syncGuardianEmergencyContact] Skipped:', err.message);
    }
  }

  async removeGuardianEmergencyContact(ownerUserId, peerUserId, peerDoc = null) {
    try {
      const owner = await Promise.resolve(User.findById(ownerUserId)).catch(() => null);
      if (!owner || typeof owner.save !== 'function') return false;
      const cleanPeerId = String(peerUserId || '').trim();
      const resolvedPeer = peerDoc || (cleanPeerId ? await Promise.resolve(User.findById(cleanPeerId).lean()).catch(() => null) : null);
      const peerCanonPhone = normalizeVnPhoneCanonical(resolvedPeer?.phoneNumber || '');
      const peerEmail = String(resolvedPeer?.email || '').trim().toLowerCase();

      const sensitive = decryptUserSensitivePayload(owner);
      const contacts = Array.isArray(sensitive.emergencyContacts)
        ? [...sensitive.emergencyContacts]
        : [];
      const filtered = contacts.filter((c) => {
        if (cleanPeerId && c?.userId && String(c.userId).trim() === cleanPeerId) return false;
        const cCanon = normalizeVnPhoneCanonical(c?.phone || '');
        if (peerCanonPhone && cCanon && cCanon === peerCanonPhone) return false;
        const cEmail = String(c?.email || '').trim().toLowerCase();
        if (peerEmail && cEmail && cEmail === peerEmail) return false;
        return true;
      });
      if (filtered.length === contacts.length) return false;

      const encrypted = buildEncryptedUserSensitiveUpdate(String(owner._id), {
        ...sensitive,
        emergencyContacts: filtered,
      });
      owner.encryptedSensitive = encrypted.encryptedSensitive;
      owner.encryptionVersion = encrypted.encryptionVersion;
      owner.encryptedAt = encrypted.encryptedAt;
      owner.emergencyContacts = [];
      owner.emergencyContactPhones = encrypted.emergencyContactPhones;
      await owner.save();
      return true;
    } catch (err) {
      console.warn('[friendService.removeGuardianEmergencyContact] Skipped:', err.message);
      return false;
    }
  }

  async _revokeGuardianLinkBothWays(userAId, userBId, io = null, { syncFamily = true } = {}) {
    const cleanA = String(userAId || '').trim();
    const cleanB = String(userBId || '').trim();
    if (!cleanA || !cleanB) return;

    const mongoose = require('mongoose');
    const dbConnected = mongoose.connection?.readyState === 1;
    const canRevokeGuardRel =
      dbConnected || GuardianRelationship.updateMany !== mongoose.Model.updateMany;
    const ChatRoom = require('../models/ChatRoom');
    const canSyncFamily =
      dbConnected ||
      chatService.syncFamilyRoomParticipants.name !== 'syncFamilyRoomParticipants' ||
      ChatRoom.find !== mongoose.Model.find;

    const [docA, docB] = await Promise.all([
      Promise.resolve(User.findById(cleanA)).catch(() => null),
      Promise.resolve(User.findById(cleanB)).catch(() => null),
    ]);

    await Promise.all([
      this.removeGuardianEmergencyContact(cleanA, cleanB, docB),
      this.removeGuardianEmergencyContact(cleanB, cleanA, docA),
      canRevokeGuardRel
        ? Promise.resolve(
            GuardianRelationship.updateMany(
              {
                $or: [
                  { requesterId: cleanA, guardianId: cleanB },
                  { requesterId: cleanB, guardianId: cleanA },
                  { userId: cleanA, guardianId: cleanB },
                  { userId: cleanB, guardianId: cleanA },
                ],
                status: { $in: ['ACTIVE', 'ACCEPTED', 'VERIFIED'] },
              },
              { $set: { status: 'REVOKED' } },
            ),
          ).catch(() => {})
        : Promise.resolve(),
    ]);

    if (syncFamily && canSyncFamily) {
      await Promise.all([
        chatService.syncFamilyRoomParticipants(cleanA, io, { removedUserId: cleanB }).catch(() => {}),
        chatService.syncFamilyRoomParticipants(cleanB, io, { removedUserId: cleanA }).catch(() => {}),
      ]);
    }
  }

  async sendRequest(currentUserId, payload = {}, io = null) {
    const cleanMe = String(currentUserId || '').trim();
    const rawRelation = String(payload.relationshipType || 'CLOSE_FRIEND').toUpperCase();
    const relationshipType = ALLOWED_RELATION_TYPES.has(rawRelation)
      ? rawRelation
      : 'CLOSE_FRIEND';
    const rawVia = String(payload.connectedVia || 'SAFE_ID').toUpperCase();
    const connectedVia = ['QR_SCAN', 'SAFE_ID', 'PHONE'].includes(rawVia) ? rawVia : 'SAFE_ID';

    let targetId = String(payload.targetUserId || '').trim();
    let qrToken = String(payload.qrToken || '').trim();

    if (!targetId && payload.query) {
      const looked = await this.lookupUser(cleanMe, payload.query, io);
      targetId = looked.user.id;
      if (!qrToken && looked.qrToken) qrToken = looked.qrToken;
    }

    if (!targetId) {
      throw new AppError('Vui lòng cung cấp targetUserId hoặc mã QR / SafeID / SĐT', 400);
    }
    if (targetId === cleanMe) {
      throw new AppError('Bạn không thể tự kết bạn với chính mình', 400);
    }

    const [meDoc, targetDoc] = await Promise.all([
      User.findById(cleanMe),
      User.findById(targetId),
    ]);
    if (!meDoc || !targetDoc) {
      throw new AppError('Không tìm thấy tài khoản người dùng', 404);
    }

    const meSafeId = await this.ensureSafeId(meDoc);
    const targetSafeId = await this.ensureSafeId(targetDoc);
    const qrVerified =
      connectedVia === 'QR_SCAN' && verifyQrToken(qrToken, targetId, targetSafeId);

    const pairKey = buildPairKey(cleanMe, targetId);
    let conn = await FriendConnection.findOne({ pairKey });

    let autoAccepted = false;
    let upgradePending = false;
    if (conn) {
      if (conn.status === 'BLOCKED') {
        throw new AppError(
          'Không thể gửi lời mời kết bạn vì kết nối này đang bị chặn.',
          403,
          { code: 'BLOCKED_BY_USER', relationStatus: 'BLOCKED', targetUserId: targetId },
        );
      }
      if (conn.status === 'ACCEPTED') {
        const prevRel = String(conn.relationshipType || 'CLOSE_FRIEND').toUpperCase();
        if (relationshipType === 'GUARDIAN_SOS' && prevRel !== 'GUARDIAN_SOS') {
          const peerAlreadyRequested =
            conn.pendingRelationshipType === 'GUARDIAN_SOS' &&
            conn.pendingUpgradeBy &&
            String(conn.pendingUpgradeBy) !== cleanMe;
          if (qrVerified || peerAlreadyRequested) {
            conn.relationshipType = 'GUARDIAN_SOS';
            conn.pendingRelationshipType = null;
            conn.pendingUpgradeBy = null;
            conn.pendingUpgradeAt = null;
            await conn.save();
            autoAccepted = true;
          } else {
            // Nhóm 53 P0-4: Cấm tự nâng 1 chiều lên GUARDIAN_SOS; lưu yêu cầu chờ peer chấp nhận
            conn.pendingRelationshipType = 'GUARDIAN_SOS';
            conn.pendingUpgradeBy = cleanMe;
            conn.pendingUpgradeAt = new Date();
            await conn.save();
            upgradePending = true;
            if (io) {
              io.to(`user:${targetId}`).emit('friend:guardian_upgrade_requested', {
                connectionId: String(conn._id),
                requesterId: cleanMe,
                requesterName: meDoc.fullName || 'Người dùng SafeSolo',
                pendingRelationshipType: 'GUARDIAN_SOS',
              });
            }
            return {
              connection: conn.toObject(),
              autoAccepted: false,
              upgradePending: true,
              qrVerified,
              directRoomId: null,
              targetUser: {
                id: targetId,
                safeId: targetSafeId,
                fullName: targetDoc.fullName || 'Người thân',
                phoneNumber: targetDoc.phoneNumber || '',
              },
            };
          }
        } else if (prevRel === 'GUARDIAN_SOS' && relationshipType !== 'GUARDIAN_SOS') {
          conn.relationshipType = relationshipType;
          conn.pendingRelationshipType = null;
          conn.pendingUpgradeBy = null;
          conn.pendingUpgradeAt = null;
          await conn.save();
          await this._revokeGuardianLinkBothWays(cleanMe, targetId, io);
          autoAccepted = true;
        } else {
          conn.relationshipType = relationshipType;
          await conn.save();
          autoAccepted = true;
        }
      } else if (conn.status === 'PENDING' && conn.recipientId === cleanMe) {
        // Mutual request -> auto-accept!
        conn.status = 'ACCEPTED';
        conn.relationshipType = relationshipType;
        conn.acceptedAt = new Date();
        await conn.save();
        autoAccepted = true;
      } else {
        conn.requesterId = cleanMe;
        conn.recipientId = targetId;
        conn.relationshipType = relationshipType;
        conn.connectedVia = connectedVia;
        conn.note = String(payload.note || '').trim().slice(0, 200);
        if (qrVerified) {
          conn.status = 'ACCEPTED';
          conn.acceptedAt = new Date();
          autoAccepted = true;
        } else {
          conn.status = 'PENDING';
        }
        await conn.save();
      }
    } else {
      conn = await FriendConnection.create({
        requesterId: cleanMe,
        recipientId: targetId,
        pairKey,
        status: qrVerified ? 'ACCEPTED' : 'PENDING',
        relationshipType,
        connectedVia,
        note: String(payload.note || '').trim().slice(0, 200),
        acceptedAt: qrVerified ? new Date() : null,
      });
      autoAccepted = qrVerified;
    }

    let directRoomId = null;
    if (autoAccepted) {
      const room = await chatService.getOrCreateDirectRoom(cleanMe, targetId);
      directRoomId = String(room._id);
      if (relationshipType === 'GUARDIAN_SOS') {
        await this.syncGuardianEmergencyContact(cleanMe, targetDoc);
        await this.syncGuardianEmergencyContact(targetId, meDoc);
        await chatService.syncFamilyRoomParticipants(cleanMe, io).catch(() => {});
      }

      const sysMsg = await chatService.createMessage(
        directRoomId,
        null,
        'SYSTEM',
        qrVerified
          ? `🤝 ${meDoc.fullName} và ${targetDoc.fullName} đã kết nối trực tiếp qua mã QR (${relationshipLabel(relationshipType)})`
          : `🤝 ${meDoc.fullName} và ${targetDoc.fullName} đã trở thành bạn bè an toàn trên SafeSolo`,
        { connectionId: String(conn._id), relationshipType },
      );
      await chatService.broadcastMessage(io, directRoomId, sysMsg);

      if (io) {
        const acceptedPayload = {
          connectionId: String(conn._id),
          roomId: directRoomId,
          relationshipType,
          connectedVia,
          autoAcceptedViaQr: qrVerified,
          requester: { id: cleanMe, safeId: meSafeId, fullName: meDoc.fullName },
          recipient: { id: targetId, safeId: targetSafeId, fullName: targetDoc.fullName },
        };
        io.to(`user:${cleanMe}`).emit('friend:request_accepted', acceptedPayload);
        io.to(`user:${targetId}`).emit('friend:request_accepted', acceptedPayload);
      }
    } else if (io) {
      io.to(`user:${targetId}`).emit('friend:request_received', {
        connectionId: String(conn._id),
        requesterId: cleanMe,
        requesterName: meDoc.fullName || 'Người dùng SafeSolo',
        requesterSafeId: meSafeId,
        requesterPhone: meDoc.phoneNumber || '',
        relationshipType,
        relationshipLabel: relationshipLabel(relationshipType),
        note: conn.note || '',
        createdAt: conn.createdAt,
      });
    }

    return {
      connection: conn.toObject(),
      autoAccepted,
      upgradePending,
      qrVerified,
      directRoomId,
      targetUser: {
        id: targetId,
        safeId: targetSafeId,
        fullName: targetDoc.fullName || 'Người thân',
        phoneNumber: targetDoc.phoneNumber || '',
      },
    };
  }

  async respondToRequest(currentUserId, { connectionId, action, relationshipType }, io = null) {
    const cleanMe = String(currentUserId || '').trim();
    const conn = await FriendConnection.findById(connectionId);
    if (!conn) throw new AppError('Không tìm thấy lời mời kết bạn', 404);

    const normalizedAction = String(action || '').toUpperCase();
    if (!['ACCEPT', 'REJECT'].includes(normalizedAction)) {
      throw new AppError('action phải là ACCEPT hoặc REJECT', 400);
    }

    // Nhóm 53 P0-4: Chấp nhận / từ chối yêu cầu nâng cấp 2 chiều lên GUARDIAN_SOS trên kết nối đã ACCEPTED
    if (conn.status === 'ACCEPTED' && conn.pendingRelationshipType === 'GUARDIAN_SOS') {
      const isParticipant = conn.requesterId === cleanMe || conn.recipientId === cleanMe;
      if (!isParticipant || String(conn.pendingUpgradeBy || '') === cleanMe) {
        throw new AppError('Bạn không có quyền xử lý yêu cầu nâng cấp Bảo hộ SOS này', 403);
      }
      let directRoomId = null;
      if (normalizedAction === 'ACCEPT') {
        conn.relationshipType = 'GUARDIAN_SOS';
        conn.pendingRelationshipType = null;
        conn.pendingUpgradeBy = null;
        conn.pendingUpgradeAt = null;
        await conn.save();

        const [requesterDoc, recipientDoc] = await Promise.all([
          User.findById(conn.requesterId),
          User.findById(conn.recipientId),
        ]);
        const room = await chatService.getOrCreateDirectRoom(conn.requesterId, conn.recipientId);
        directRoomId = String(room._id);
        if (requesterDoc && recipientDoc) {
          await this.syncGuardianEmergencyContact(conn.requesterId, recipientDoc);
          await this.syncGuardianEmergencyContact(conn.recipientId, requesterDoc);
          await chatService.syncFamilyRoomParticipants(conn.requesterId, io).catch(() => {});
        }
        if (io) {
          const payload = {
            connectionId: String(conn._id),
            roomId: directRoomId,
            relationshipType: 'GUARDIAN_SOS',
            requester: { id: conn.requesterId, fullName: requesterDoc?.fullName || 'Người dùng' },
            recipient: { id: conn.recipientId, fullName: recipientDoc?.fullName || 'Người dùng' },
          };
          io.to(`user:${conn.requesterId}`).emit('friend:request_accepted', payload);
          io.to(`user:${conn.recipientId}`).emit('friend:request_accepted', payload);
        }
      } else {
        conn.pendingRelationshipType = null;
        conn.pendingUpgradeBy = null;
        conn.pendingUpgradeAt = null;
        await conn.save();
      }
      return {
        connection: conn.toObject(),
        directRoomId,
      };
    }

    if (conn.recipientId !== cleanMe) {
      throw new AppError('Bạn không có quyền xử lý lời mời này', 403);
    }

    if (relationshipType && ALLOWED_RELATION_TYPES.has(String(relationshipType).toUpperCase())) {
      conn.relationshipType = String(relationshipType).toUpperCase();
    }

    let directRoomId = null;
    if (normalizedAction === 'ACCEPT') {
      conn.status = 'ACCEPTED';
      conn.acceptedAt = new Date();
      await conn.save();

      const [requesterDoc, recipientDoc] = await Promise.all([
        User.findById(conn.requesterId),
        User.findById(conn.recipientId),
      ]);

      const room = await chatService.getOrCreateDirectRoom(conn.requesterId, conn.recipientId);
      directRoomId = String(room._id);

      if (conn.relationshipType === 'GUARDIAN_SOS' && requesterDoc && recipientDoc) {
        await this.syncGuardianEmergencyContact(conn.requesterId, recipientDoc);
        await this.syncGuardianEmergencyContact(conn.recipientId, requesterDoc);
        await chatService.syncFamilyRoomParticipants(conn.requesterId, io).catch(() => {});
      }

      const sysMsg = await chatService.createMessage(
        directRoomId,
        null,
        'SYSTEM',
        `🤝 Đã chấp nhận kết nối (${relationshipLabel(conn.relationshipType)}). Hai bạn có thể nhắn tin, chia sẻ Khoảnh khắc & gọi điện ngay!`,
        { connectionId: String(conn._id), relationshipType: conn.relationshipType },
      );
      await chatService.broadcastMessage(io, directRoomId, sysMsg);

      if (io) {
        const payload = {
          connectionId: String(conn._id),
          roomId: directRoomId,
          relationshipType: conn.relationshipType,
          requester: {
            id: conn.requesterId,
            fullName: requesterDoc?.fullName || 'Người dùng',
          },
          recipient: {
            id: conn.recipientId,
            fullName: recipientDoc?.fullName || 'Người dùng',
          },
        };
        io.to(`user:${conn.requesterId}`).emit('friend:request_accepted', payload);
        io.to(`user:${conn.recipientId}`).emit('friend:request_accepted', payload);
      }
    } else {
      conn.status = 'REJECTED';
      await conn.save();
    }

    return {
      connection: conn.toObject(),
      directRoomId,
    };
  }

  async listFriendsAndRequests(currentUserId, io = null) {
    const cleanMe = String(currentUserId || '').trim();
    const onlineSet = chatService.getOnlineUserIdSet(io);

    const connections = await FriendConnection.find({
      $or: [{ requesterId: cleanMe }, { recipientId: cleanMe }],
      status: { $in: ['ACCEPTED', 'PENDING'] },
    })
      .sort({ updatedAt: -1 })
      .lean();

    const otherIds = new Set();
    for (const c of connections) {
      otherIds.add(c.requesterId === cleanMe ? c.recipientId : c.requesterId);
    }

    const users = otherIds.size
      ? await User.find({ _id: { $in: [...otherIds] } })
      : [];
    const userMap = new Map();
    for (const u of users) {
      const safeId = await this.ensureSafeId(u);
      userMap.set(String(u._id), { ...u.toObject(), safeId });
    }

    const friends = [];
    const incomingRequests = [];
    const outgoingRequests = [];

    for (const c of connections) {
      const isRequester = c.requesterId === cleanMe;
      const otherId = isRequester ? c.recipientId : c.requesterId;
      const u = userMap.get(String(otherId));
      if (!u) continue;

      const entry = {
        connectionId: String(c._id),
        id: String(u._id),
        safeId: u.safeId || '',
        fullName: u.fullName || u.phoneNumber || 'Người dùng SafeSolo',
        phoneNumber: u.phoneNumber || '',
        avatar: u.avatar || null,
        role: u.role || 'user',
        isHero: Boolean(u.isHero || u.role === 'hero'),
        relationshipType: c.relationshipType || 'CLOSE_FRIEND',
        relationshipLabel: relationshipLabel(c.relationshipType),
        pendingRelationshipType: c.pendingRelationshipType || null,
        pendingUpgradeBy: c.pendingUpgradeBy || null,
        isIncomingGuardianUpgrade: Boolean(
          c.status === 'ACCEPTED' &&
            c.pendingRelationshipType === 'GUARDIAN_SOS' &&
            c.pendingUpgradeBy &&
            String(c.pendingUpgradeBy) !== cleanMe,
        ),
        connectedVia: c.connectedVia || 'SAFE_ID',
        isFavorite: Array.isArray(c.favoriteByUsers) && c.favoriteByUsers.includes(cleanMe),
        isOnline: onlineSet.has(String(u._id)),
        isSleeping: isUserSleeping(u),
        sleepModeUntil: u.sleepModeUntil || null,
        currentStatus: u.currentStatus || 'SAFE',
        note: c.note || '',
        createdAt: c.createdAt,
        acceptedAt: c.acceptedAt,
      };

      if (c.status === 'ACCEPTED') {
        friends.push(entry);
      } else if (!isRequester) {
        incomingRequests.push(entry);
      } else {
        outgoingRequests.push(entry);
      }
    }

    friends.sort((a, b) => {
      if (a.isFavorite !== b.isFavorite) return a.isFavorite ? -1 : 1;
      if (a.isOnline !== b.isOnline) return a.isOnline ? -1 : 1;
      if (a.relationshipType === 'GUARDIAN_SOS' && b.relationshipType !== 'GUARDIAN_SOS') return -1;
      if (b.relationshipType === 'GUARDIAN_SOS' && a.relationshipType !== 'GUARDIAN_SOS') return 1;
      return a.fullName.localeCompare(b.fullName, 'vi');
    });

    const speedDial = friends.filter((f) => f.isFavorite).slice(0, 4);

    return {
      friends,
      incomingRequests,
      outgoingRequests,
      speedDial: speedDial.length > 0 ? speedDial : friends.slice(0, 4),
    };
  }

  async updateConnection(currentUserId, connectionId, updates = {}) {
    const cleanMe = String(currentUserId || '').trim();
    const conn = await FriendConnection.findById(connectionId);
    if (!conn) throw new AppError('Không tìm thấy kết nối bạn bè', 404);
    if (conn.requesterId !== cleanMe && conn.recipientId !== cleanMe) {
      throw new AppError('Không có quyền chỉnh sửa kết nối này', 403);
    }

    const otherId = conn.requesterId === cleanMe ? conn.recipientId : conn.requesterId;
    const prevRel = String(conn.relationshipType || 'CLOSE_FRIEND').toUpperCase();
    let upgradePending = false;
    let downgradedFromGuardian = false;

    if (updates.relationshipType) {
      const rel = String(updates.relationshipType).toUpperCase();
      if (ALLOWED_RELATION_TYPES.has(rel)) {
        if (rel === 'GUARDIAN_SOS' && prevRel !== 'GUARDIAN_SOS' && conn.status === 'ACCEPTED') {
          const peerAlreadyRequested =
            conn.pendingRelationshipType === 'GUARDIAN_SOS' &&
            conn.pendingUpgradeBy &&
            String(conn.pendingUpgradeBy) !== cleanMe;
          if (peerAlreadyRequested) {
            conn.relationshipType = 'GUARDIAN_SOS';
            conn.pendingRelationshipType = null;
            conn.pendingUpgradeBy = null;
            conn.pendingUpgradeAt = null;
            const [meDoc, otherDoc] = await Promise.all([
              User.findById(cleanMe),
              User.findById(otherId),
            ]);
            if (meDoc && otherDoc) {
              await this.syncGuardianEmergencyContact(cleanMe, otherDoc);
              await this.syncGuardianEmergencyContact(otherId, meDoc);
            }
          } else {
            // Nhóm 53 P0-4: Không cho phép tự nâng 1 chiều lên GUARDIAN_SOS
            conn.pendingRelationshipType = 'GUARDIAN_SOS';
            conn.pendingUpgradeBy = cleanMe;
            conn.pendingUpgradeAt = new Date();
            upgradePending = true;
          }
        } else {
          if (prevRel === 'GUARDIAN_SOS' && rel !== 'GUARDIAN_SOS') {
            downgradedFromGuardian = true;
          }
          conn.relationshipType = rel;
          conn.pendingRelationshipType = null;
          conn.pendingUpgradeBy = null;
          conn.pendingUpgradeAt = null;
        }
      }
    }

    if (typeof updates.isFavorite === 'boolean') {
      const favs = new Set(conn.favoriteByUsers || []);
      if (updates.isFavorite) {
        favs.add(cleanMe);
      } else {
        favs.delete(cleanMe);
      }
      conn.favoriteByUsers = [...favs];
    }

    await conn.save();
    if (conn.status === 'ACCEPTED') {
      if (downgradedFromGuardian) {
        await this._revokeGuardianLinkBothWays(cleanMe, otherId, null);
      } else if (conn.relationshipType === 'GUARDIAN_SOS') {
        await chatService.syncFamilyRoomParticipants(cleanMe, null).catch(() => {});
      }
    }
    return {
      ...conn.toObject(),
      upgradePending,
    };
  }

  async removeConnection(currentUserId, connectionId, io = null) {
    const cleanMe = String(currentUserId || '').trim();
    const conn = await FriendConnection.findById(connectionId);
    if (!conn) throw new AppError('Không tìm thấy kết nối bạn bè', 404);
    if (conn.requesterId !== cleanMe && conn.recipientId !== cleanMe) {
      throw new AppError('Không có quyền xóa kết nối này', 403);
    }
    const otherId = conn.requesterId === cleanMe ? conn.recipientId : conn.requesterId;
    await FriendConnection.deleteOne({ _id: connectionId });

    // Lock any existing 1-1 DIRECT ChatRoom to READ_ONLY so unfriended peers cannot message/call
    const ChatRoom = require('../models/ChatRoom');
    await ChatRoom.updateMany(
      { roomType: 'DIRECT', participantIds: { $all: [cleanMe, otherId], $size: 2 } },
      { $set: { status: 'READ_ONLY', closedAt: new Date() } },
    ).catch(() => {});

    // Nhóm 53 P0-4: Luôn dọn đối xứng emergencyContacts, GuardianRelationship & phòng Gia đình
    await this._revokeGuardianLinkBothWays(cleanMe, otherId, io);

    if (io) {
      const removedPayload = {
        connectionId: String(connectionId),
        removedBy: cleanMe,
        peerId: otherId,
      };
      io.to(`user:${cleanMe}`).emit('friend:removed', removedPayload);
      io.to(`user:${otherId}`).emit('friend:removed', {
        connectionId: String(connectionId),
        removedBy: cleanMe,
        peerId: cleanMe,
      });
    }

    return { deletedId: String(connectionId), peerId: otherId };
  }

  async blockUser(currentUserId, targetUserId, io = null) {
    const cleanMe = String(currentUserId || '').trim();
    const cleanTarget = String(targetUserId || '').trim();
    if (!cleanTarget || cleanTarget === cleanMe) {
      throw new AppError('Tài khoản cần chặn không hợp lệ', 400);
    }
    const pairKey = buildPairKey(cleanMe, cleanTarget);
    let conn = await FriendConnection.findOne({ pairKey });
    if (conn) {
      conn.requesterId = cleanMe;
      conn.recipientId = cleanTarget;
      conn.status = 'BLOCKED';
      conn.relationshipType = 'CLOSE_FRIEND';
      conn.pendingRelationshipType = null;
      conn.pendingUpgradeBy = null;
      conn.pendingUpgradeAt = null;
      await conn.save();
    } else {
      conn = await FriendConnection.create({
        requesterId: cleanMe,
        recipientId: cleanTarget,
        pairKey,
        status: 'BLOCKED',
        relationshipType: 'CLOSE_FRIEND',
        connectedVia: 'SAFE_ID',
      });
    }

    const ChatRoom = require('../models/ChatRoom');
    await ChatRoom.updateMany(
      { roomType: 'DIRECT', participantIds: { $all: [cleanMe, cleanTarget], $size: 2 } },
      { $set: { status: 'READ_ONLY', closedAt: new Date() } },
    ).catch(() => {});

    // Nhóm 53 P0-4: Dọn sạch ICE/Guardian/phòng Gia đình & chặn luôn điều phối Hiệp sĩ
    await Promise.all([
      this._revokeGuardianLinkBothWays(cleanMe, cleanTarget, io),
      User.updateOne(
        { _id: cleanMe },
        { $addToSet: { blockedHeroIds: cleanTarget } },
      ).catch(() => {}),
    ]);

    if (io) {
      io.to(`user:${cleanMe}`).emit('friend:removed', { peerId: cleanTarget, reason: 'BLOCKED' });
      io.to(`user:${cleanTarget}`).emit('friend:removed', { peerId: cleanMe, reason: 'BLOCKED' });
    }

    return { connection: conn.toObject() };
  }

  async unblockUser(currentUserId, targetUserId) {
    const cleanMe = String(currentUserId || '').trim();
    const cleanTarget = String(targetUserId || '').trim();
    const pairKey = buildPairKey(cleanMe, cleanTarget);
    const conn = await FriendConnection.findOne({ pairKey, status: 'BLOCKED' });
    if (!conn) throw new AppError('Không tìm thấy trạng thái chặn', 404);
    if (conn.requesterId !== cleanMe) {
      throw new AppError('Chỉ người đã chặn mới có thể bỏ chặn', 403);
    }
    await FriendConnection.deleteOne({ _id: conn._id });
    await User.updateOne(
      { _id: cleanMe },
      { $pull: { blockedHeroIds: cleanTarget } },
    ).catch(() => {});
    return { unblockedUserId: cleanTarget };
  }

  async getRelationshipState(userIdA, userIdB) {
    const cleanA = String(userIdA || '').trim();
    const cleanB = String(userIdB || '').trim();
    if (!cleanA || !cleanB) return { status: 'NONE', connection: null };
    if (cleanA === cleanB) return { status: 'SELF', connection: null };
    const pairKey = buildPairKey(cleanA, cleanB);
    const conn = await FriendConnection.findOne({ pairKey }).lean();
    if (!conn) return { status: 'NONE', connection: null };
    if (conn.status === 'ACCEPTED') return { status: 'ACCEPTED', connection: conn };
    if (conn.status === 'BLOCKED') return { status: 'BLOCKED', connection: conn };
    if (conn.status === 'PENDING') {
      return {
        status: conn.requesterId === cleanA ? 'PENDING_OUTGOING' : 'PENDING_INCOMING',
        connection: conn,
      };
    }
    return { status: conn.status || 'NONE', connection: conn };
  }

  async areAcceptedFriends(userIdA, userIdB) {
    const state = await this.getRelationshipState(userIdA, userIdB);
    return state.status === 'ACCEPTED';
  }

  isAdminRole(role) {
    return isAdminRole(role);
  }

  async hasAdminDirectPrivilege(userIdA, userIdB) {
    const cleanA = String(userIdA || '').trim();
    const cleanB = String(userIdB || '').trim();
    if (!cleanA || !cleanB || cleanA === cleanB) return false;
    const docs = await findUsersByIdsSafe([cleanA, cleanB]);
    if (!Array.isArray(docs) || docs.length === 0) return false;
    const idSet = new Set([cleanA, cleanB]);
    return docs.some(
      (u) => u && idSet.has(String(u._id || u.id || '')) && u.isActive !== false && isAdminRole(u.role),
    );
  }

  async canDirectCommunicate(userIdA, userIdB) {
    const cleanA = String(userIdA || '').trim();
    const cleanB = String(userIdB || '').trim();
    if (!cleanA || !cleanB) {
      return { allowed: false, status: 'NONE', isAdminDirect: false, connection: null };
    }
    if (cleanA === cleanB) {
      return { allowed: true, status: 'SELF', isAdminDirect: false, connection: null };
    }
    const state = await this.getRelationshipState(cleanA, cleanB);
    if (state.status === 'ACCEPTED') {
      return { allowed: true, status: 'ACCEPTED', isAdminDirect: false, connection: state.connection };
    }
    if (state.status === 'BLOCKED') {
      return { allowed: false, status: 'BLOCKED', isAdminDirect: false, connection: state.connection };
    }
    if (await this.hasAdminDirectPrivilege(cleanA, cleanB)) {
      return {
        allowed: true,
        status: 'ADMIN_DIRECT',
        isAdminDirect: true,
        connection: state.connection || null,
      };
    }
    return { allowed: false, status: state.status, isAdminDirect: false, connection: state.connection };
  }

  async assertAcceptedFriends(userIdA, userIdB, actionLabel = 'nhắn tin và gọi điện') {
    const cleanA = String(userIdA || '').trim();
    const cleanB = String(userIdB || '').trim();
    if (!cleanA || !cleanB) {
      throw new AppError('Thiếu thông tin người dùng', 400);
    }
    if (cleanA === cleanB) return { status: 'SELF', connection: null };

    const state = await this.getRelationshipState(cleanA, cleanB);
    if (state.status === 'ACCEPTED') {
      return state;
    }
    if (state.status === 'BLOCKED') {
      throw new AppError(
        `Không thể ${actionLabel} vì một trong hai người đã bật chế độ chặn.`,
        403,
        { code: 'BLOCKED_BY_USER', relationStatus: 'BLOCKED', targetUserId: cleanB },
      );
    }
    if (await this.hasAdminDirectPrivilege(cleanA, cleanB)) {
      return {
        status: 'ADMIN_DIRECT',
        isAdminDirect: true,
        connection: state.connection || null,
      };
    }
    const hint =
      state.status === 'PENDING_OUTGOING'
        ? 'Lời mời kết bạn đã được gửi. Vui lòng đợi đối phương chấp nhận trước khi'
        : state.status === 'PENDING_INCOMING'
          ? 'Người này đã gửi lời mời kết bạn cho bạn. Hãy chấp nhận kết bạn trước khi'
          : 'Hai bạn chưa kết bạn trên SafeSolo. Vui lòng kết bạn trước khi';
    throw new AppError(
      `${hint} ${actionLabel}.`,
      403,
      {
        code: 'FRIENDSHIP_REQUIRED',
        relationStatus: state.status,
        targetUserId: cleanB,
        connectionId: state.connection?._id ? String(state.connection._id) : null,
      },
    );
  }

  async getAcceptedFriendIds(userId) {
    const cleanId = String(userId || '').trim();
    if (!cleanId) return [];
    const list = await FriendConnection.find({
      status: 'ACCEPTED',
      $or: [{ requesterId: cleanId }, { recipientId: cleanId }],
    }).lean();
    return list.map((c) => (c.requesterId === cleanId ? c.recipientId : c.requesterId));
  }

  _getInviteSecret() {
    return process.env.OTP_HMAC_SECRET || process.env.JWT_SECRET || QR_SECRET;
  }

  _signEmergencyInvitePayload(encodedPayload) {
    return crypto
      .createHmac('sha256', this._getInviteSecret())
      .update(`emg_invite:${encodedPayload}`)
      .digest('base64url')
      .slice(0, 22);
  }

  _decodeEmergencyInviteCode(code) {
    const clean = String(code || '').trim();
    const parts = clean.split('.');
    if (parts.length !== 2 || !parts[0] || !parts[1]) {
      throw new AppError('Mã mời người thân khẩn cấp không hợp lệ.', 400);
    }
    const [encoded, sig] = parts;
    const expected = this._signEmergencyInvitePayload(encoded);
    const sigBuf = Buffer.from(sig);
    const expBuf = Buffer.from(expected);
    if (sigBuf.length !== expBuf.length || !crypto.timingSafeEqual(sigBuf, expBuf)) {
      throw new AppError('Chữ ký mã mời người thân không hợp lệ.', 403);
    }
    let parsed;
    try {
      parsed = JSON.parse(Buffer.from(encoded, 'base64url').toString('utf8'));
    } catch (_err) {
      throw new AppError('Dữ liệu mã mời bị lỗi.', 400);
    }
    if (!parsed?.inviterId || !parsed?.exp || Date.now() > Number(parsed.exp)) {
      throw new AppError('Liên kết mời người thân đã hết hạn.', 410);
    }
    return parsed;
  }

  async createEmergencyInvite(userId, { label = '', ttlDays = 7 } = {}) {
    const cleanId = String(userId || '').trim();
    const inviter = await User.findById(cleanId);
    if (!inviter) {
      throw new AppError('Không tìm thấy tài khoản người mời.', 404);
    }
    const safeId = await this.ensureSafeId(inviter);
    const safeTtlDays = Math.min(30, Math.max(1, Number(ttlDays) || 7));
    const exp = Date.now() + safeTtlDays * 24 * 60 * 60 * 1000;
    const payloadObj = {
      inviterId: cleanId,
      rel: 'GUARDIAN_SOS',
      label: String(label || '').trim().slice(0, 48),
      exp,
    };
    const encoded = Buffer.from(JSON.stringify(payloadObj), 'utf8').toString('base64url');
    const sig = this._signEmergencyInvitePayload(encoded);
    const code = `${encoded}.${sig}`;
    return {
      code,
      invitePath: `/invite/${code}`,
      relationshipType: 'GUARDIAN_SOS',
      inviterName: inviter.fullName || 'Người dùng SafeSolo',
      inviterSafeId: safeId,
      expiresAt: new Date(exp).toISOString(),
    };
  }

  async resolveEmergencyInvite(code) {
    const decoded = this._decodeEmergencyInviteCode(code);
    const inviter = await User.findById(decoded.inviterId)
      .select('_id fullName safeId avatar')
      .lean();
    if (!inviter) {
      throw new AppError('Người gửi lời mời không còn tồn tại.', 404);
    }
    return {
      inviterId: String(inviter._id),
      inviterName: inviter.fullName || 'Người dùng SafeSolo',
      inviterSafeId: inviter.safeId || '',
      inviterAvatar: inviter.avatar || null,
      relationshipType: 'GUARDIAN_SOS',
      label: decoded.label || '',
      expiresAt: new Date(decoded.exp).toISOString(),
    };
  }

  async acceptEmergencyInvite(accepterId, code, io = null) {
    const cleanAccepter = String(accepterId || '').trim();
    const decoded = this._decodeEmergencyInviteCode(code);
    const inviterId = String(decoded.inviterId || '').trim();
    if (!cleanAccepter || !inviterId) {
      throw new AppError('Thiếu thông tin xác nhận lời mời.', 400);
    }
    if (cleanAccepter === inviterId) {
      throw new AppError('Không thể tự chấp nhận liên kết mời của chính mình.', 400);
    }

    const [inviterDoc, accepterDoc] = await Promise.all([
      User.findById(inviterId),
      User.findById(cleanAccepter),
    ]);
    if (!inviterDoc || !accepterDoc) {
      throw new AppError('Không tìm thấy tài khoản người dùng.', 404);
    }

    const pairKey = buildPairKey(inviterId, cleanAccepter);
    let conn = await FriendConnection.findOne({ pairKey });
    if (conn && conn.status === 'BLOCKED') {
      throw new AppError('Không thể chấp nhận lời mời vì kết nối đang bị chặn.', 403);
    }
    if (!conn) {
      conn = await FriendConnection.create({
        requesterId: inviterId,
        recipientId: cleanAccepter,
        pairKey,
        status: 'ACCEPTED',
        relationshipType: 'GUARDIAN_SOS',
        connectedVia: 'QR_SCAN',
        acceptedAt: new Date(),
      });
    } else {
      conn.status = 'ACCEPTED';
      conn.relationshipType = 'GUARDIAN_SOS';
      conn.pendingRelationshipType = null;
      conn.pendingUpgradeBy = null;
      conn.pendingUpgradeAt = null;
      conn.acceptedAt = conn.acceptedAt || new Date();
      await conn.save();
    }

    await Promise.all([
      chatService.syncFamilyRoomParticipants(inviterId, io).catch(() => null),
      chatService.syncFamilyRoomParticipants(cleanAccepter, io).catch(() => null),
    ]);

    if (io) {
      io.to(`user:${inviterId}`).emit('friend:invite_accepted', {
        connectionId: String(conn._id),
        accepterId: cleanAccepter,
        accepterName: accepterDoc.fullName || 'Người thân SafeSolo',
        relationshipType: 'GUARDIAN_SOS',
      });
    }

    return {
      accepted: true,
      connection: conn.toObject ? conn.toObject() : conn,
      inviter: {
        id: inviterId,
        fullName: inviterDoc.fullName || 'Người dùng SafeSolo',
        safeId: inviterDoc.safeId || '',
      },
      relationshipType: 'GUARDIAN_SOS',
    };
  }
}

module.exports = new FriendService();
