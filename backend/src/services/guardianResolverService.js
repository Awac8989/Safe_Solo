const os = require('os');

const User = require('../models/User');
const FriendConnection = require('../models/FriendConnection');
const GuardianRelationship = require('../models/GuardianRelationship');
const MedicalProfile = require('../models/MedicalProfile');
const { decryptUserSensitivePayload } = require('../lib/userSensitiveCodec');
const { decryptMedicalPayload } = require('../lib/medicalProfileCodec');

function normalizeVnPhoneCanonical(rawPhone) {
  const digits = String(rawPhone || '').replace(/\D/g, '');
  if (!digits) return '';
  if (digits.startsWith('84') && digits.length >= 10) {
    return `0${digits.slice(2)}`;
  }
  return digits;
}

function getPhoneLookupVariants(rawPhone) {
  const raw = String(rawPhone || '').trim();
  const canonical = normalizeVnPhoneCanonical(raw);
  const out = new Set();
  if (raw) out.add(raw);
  if (canonical) {
    out.add(canonical);
    if (canonical.startsWith('0') && canonical.length >= 9) {
      out.add(`+84${canonical.slice(1)}`);
      out.add(`84${canonical.slice(1)}`);
    }
  }
  return [...out];
}

function isPrivateOrLoopbackHost(rawUrl) {
  const raw = String(rawUrl || '').trim();
  if (!raw) return true;
  let host = raw;
  try {
    const parsed = new URL(raw.includes('://') ? raw : `https://${raw}`);
    host = parsed.hostname || '';
  } catch (_) {
    host = raw
      .replace(/^[a-z]+:\/\//i, '')
      .split('/')[0]
      .replace(/:\d+$/, '');
  }
  host = host.replace(/^\[|\]$/g, '').trim().toLowerCase();
  if (!host) return true;
  if (
    host === 'localhost' ||
    host === '0.0.0.0' ||
    host === '::1' ||
    host.startsWith('127.') ||
    host.startsWith('10.') ||
    host.startsWith('192.168.')
  ) {
    return true;
  }
  const m172 = /^172\.(\d{1,3})\./.exec(host);
  if (m172) {
    const secondOctet = Number(m172[1]);
    if (secondOctet >= 16 && secondOctet <= 31) {
      return true;
    }
  }
  return false;
}

function normalizeSiteAddressToUrl(rawSite) {
  const clean = String(rawSite || '').trim().replace(/\/+$/, '');
  if (!clean || clean.startsWith(':')) return '';
  if (isPrivateOrLoopbackHost(clean)) return '';
  return /^https?:\/\//i.test(clean) ? clean : `https://${clean}`;
}

let _warnedMissingProdPublicUrl = false;

function getPublicWebBaseUrl(overrideUrl = null) {
  const isProd = String(process.env.NODE_ENV || '').trim().toLowerCase() === 'production';
  const candidates = [
    overrideUrl,
    process.env.PUBLIC_WEB_URL,
    process.env.WEB_ADMIN_PUBLIC_URL,
    normalizeSiteAddressToUrl(process.env.SAFESOLO_SITE_ADDRESS),
  ]
    .map((v) => String(v || '').trim().replace(/\/+$/, ''))
    .filter(Boolean);

  if (isProd) {
    const validProd = candidates.find((url) => !isPrivateOrLoopbackHost(url));
    if (validProd) return validProd;
    if (!_warnedMissingProdPublicUrl) {
      _warnedMissingProdPublicUrl = true;
      console.warn('[SafeSolo] PUBLIC_WEB_URL is not configured in production');
    }
    return '';
  }

  const nonLoopback = candidates.find(
    (url) => !url.includes('localhost') && !url.includes('127.0.0.1'),
  );
  if (nonLoopback) {
    return nonLoopback;
  }

  try {
    const nets = os.networkInterfaces();
    const candidatesIp = [];
    for (const iface of Object.values(nets)) {
      for (const info of iface || []) {
        if (info.family === 'IPv4' && !info.internal && info.address) {
          candidatesIp.push(info.address);
        }
      }
    }
    const preferred =
      candidatesIp.find((ip) => ip.startsWith('192.168.')) ||
      candidatesIp.find((ip) => ip.startsWith('10.')) ||
      candidatesIp[0];
    if (preferred) {
      return `http://${preferred}:5173`;
    }
  } catch (_) {}

  return candidates[0] || 'http://localhost:5173';
}

/**
 * Hợp nhất toàn bộ Người bảo hộ thật của một người dùng từ 3 nguồn:
 * 1. FriendConnection (relationshipType === 'GUARDIAN_SOS', status === 'ACCEPTED')
 * 2. User.emergencyContacts (đã giải mã + đối chiếu tài khoản SafeSolo theo SĐT/Email)
 * 3. GuardianRelationship (status === 'ACTIVE' | 'ACCEPTED')
 */
async function resolveGuardiansForUser(victimId) {
  const cleanId = String(victimId || '').trim();
  if (!cleanId) return [];

  const [victimDoc, friendConns, legacyRels] = await Promise.all([
    User.findById(cleanId).lean(),
    FriendConnection.find({
      status: { $in: ['ACCEPTED', 'BLOCKED'] },
      $or: [{ requesterId: cleanId }, { recipientId: cleanId }],
    }).lean(),
    GuardianRelationship.find({
      $or: [{ requesterId: cleanId }, { userId: cleanId }, { seniorId: cleanId }],
      status: { $in: ['ACTIVE', 'ACCEPTED', 'VERIFIED'] },
    })
      .lean()
      .catch(() => []),
  ]);

  const byKey = new Map();
  const candidateUserIds = new Set();
  const blockedIds = new Set();
  const acceptedFriendConns = [];
  const phoneVariants = new Set();
  const emailsToLookup = new Set();

  for (const conn of friendConns || []) {
    const status = String(conn?.status || '').toUpperCase();
    const peerId =
      String(conn.requesterId) === cleanId
        ? String(conn.recipientId)
        : String(conn.requesterId);
    if (!peerId || peerId === cleanId) continue;
    if (status === 'BLOCKED') {
      blockedIds.add(peerId);
      candidateUserIds.add(peerId);
    } else if (
      status === 'ACCEPTED' &&
      String(conn?.relationshipType || '').toUpperCase() === 'GUARDIAN_SOS'
    ) {
      acceptedFriendConns.push(conn);
      candidateUserIds.add(peerId);
    }
  }

  for (const rel of legacyRels || []) {
    const gid = String(rel.guardianId || rel.guardianUserId || '').trim();
    if (gid && gid !== cleanId) {
      candidateUserIds.add(gid);
    }
  }

  const decryptedContacts = victimDoc
    ? decryptUserSensitivePayload(victimDoc).emergencyContacts || []
    : [];

  for (const c of decryptedContacts) {
    if (c?.userId && String(c.userId) !== cleanId) {
      candidateUserIds.add(String(c.userId));
    }
    if (c?.phone) {
      for (const v of getPhoneLookupVariants(c.phone)) {
        phoneVariants.add(v);
      }
    }
    if (c?.email) {
      emailsToLookup.add(String(c.email).trim().toLowerCase());
    }
  }

  const userQueries = [];
  if (candidateUserIds.size) userQueries.push({ _id: { $in: [...candidateUserIds] } });
  if (phoneVariants.size) userQueries.push({ phoneNumber: { $in: [...phoneVariants] } });
  if (emailsToLookup.size) userQueries.push({ email: { $in: [...emailsToLookup] } });

  const matchedUsers = userQueries.length
    ? await User.find({ $or: userQueries }).lean()
    : [];

  const userById = new Map();
  const userByPhone = new Map();
  const userByEmail = new Map();
  for (const u of matchedUsers) {
    if (String(u._id) === cleanId) continue;
    userById.set(String(u._id), u);
    const canon = normalizeVnPhoneCanonical(u.phoneNumber);
    if (canon) userByPhone.set(canon, u);
    if (u.email) userByEmail.set(String(u.email).trim().toLowerCase(), u);
  }

  const upsertGuardian = (entry) => {
    const uid = entry.userId ? String(entry.userId).trim() : null;
    if (uid && uid === cleanId) return;
    const canonPhone = normalizeVnPhoneCanonical(entry.phone);
    const cleanEmail = String(entry.email || '').trim().toLowerCase();
    const dedupKey = uid ? `u:${uid}` : canonPhone ? `p:${canonPhone}` : cleanEmail ? `e:${cleanEmail}` : null;
    if (!dedupKey) return;

    const existing = byKey.get(dedupKey);
    if (!existing) {
      byKey.set(dedupKey, {
        userId: uid,
        name: String(entry.name || 'Người bảo hộ').trim(),
        phone: String(entry.phone || '').trim(),
        email: cleanEmail,
        relation: String(entry.relation || 'Người bảo hộ SOS').trim(),
        telegramChatId: entry.telegramChatId ? String(entry.telegramChatId).trim() : null,
        pushTokens: Array.isArray(entry.pushTokens) ? [...entry.pushTokens] : [],
        sources: [entry.source || 'EMERGENCY_CONTACT'],
        verificationStatus: entry.verificationStatus
          ? String(entry.verificationStatus).toUpperCase()
          : null,
      });
    } else {
      if (!existing.userId && uid) existing.userId = uid;
      if (!existing.email && cleanEmail) existing.email = cleanEmail;
      if (!existing.phone && entry.phone) existing.phone = String(entry.phone).trim();
      if (!existing.telegramChatId && entry.telegramChatId) {
        existing.telegramChatId = String(entry.telegramChatId).trim();
      }
      if (Array.isArray(entry.pushTokens) && entry.pushTokens.length) {
        existing.pushTokens = [...new Set([...existing.pushTokens, ...entry.pushTokens])];
      }
      if (entry.source && !existing.sources.includes(entry.source)) {
        existing.sources.push(entry.source);
      }
      if (
        entry.verificationStatus &&
        (!existing.verificationStatus ||
          String(entry.verificationStatus).toUpperCase() === 'VERIFIED')
      ) {
        existing.verificationStatus = String(entry.verificationStatus).toUpperCase();
      }
    }
  };

  // Priority 1: Accepted GUARDIAN_SOS friends
  for (const conn of acceptedFriendConns) {
    const peerId =
      String(conn.requesterId) === cleanId
        ? String(conn.recipientId)
        : String(conn.requesterId);
    const u = userById.get(peerId);
    if (u) {
      upsertGuardian({
        userId: String(u._id),
        name: u.fullName || 'Người bảo hộ SafeSolo',
        phone: u.phoneNumber || '',
        email: u.email || '',
        relation: 'Người bảo hộ SOS (SafeSolo)',
        telegramChatId: u.telegramChatId || null,
        pushTokens: u.pushTokens || [],
        source: 'FRIEND_GUARDIAN_SOS',
      });
    }
  }

  // Priority 2: Legacy GuardianRelationship
  for (const rel of legacyRels || []) {
    const gid = String(rel.guardianId || rel.guardianUserId || '').trim();
    const u = userById.get(gid);
    if (u) {
      upsertGuardian({
        userId: String(u._id),
        name: u.fullName || 'Người bảo hộ',
        phone: u.phoneNumber || '',
        email: u.email || '',
        relation: rel.relation || 'Người bảo hộ',
        telegramChatId: u.telegramChatId || null,
        pushTokens: u.pushTokens || [],
        source: 'GUARDIAN_RELATIONSHIP',
      });
    }
  }

  // Priority 3: Decrypted emergencyContacts (enriched with registered SafeSolo User)
  for (const c of decryptedContacts) {
    const canon = normalizeVnPhoneCanonical(c.phone);
    const cleanEmail = String(c.email || '').trim().toLowerCase();
    const matched =
      (c.userId ? userById.get(String(c.userId)) : null) ||
      (canon ? userByPhone.get(canon) : null) ||
      (cleanEmail ? userByEmail.get(cleanEmail) : null);

    upsertGuardian({
      userId: matched ? String(matched._id) : c.userId || null,
      name: c.name || matched?.fullName || 'Người thân ICE',
      phone: c.phone || matched?.phoneNumber || '',
      email: cleanEmail || matched?.email || '',
      relation: c.relation || 'Người thân khẩn cấp',
      telegramChatId: c.telegramChatId || matched?.telegramChatId || null,
      pushTokens: matched?.pushTokens || [],
      source: 'EMERGENCY_CONTACT',
      verificationStatus: String(c.verificationStatus || 'PENDING').toUpperCase(),
    });
  }

  // Nhóm 53 P0-4: Lọc triệt để mọi người dùng đã bị BLOCKED (theo userId, SĐT chuẩn VN và email)
  if (blockedIds.size > 0) {
    const blockedPhones = new Set();
    const blockedEmails = new Set();
    for (const bid of blockedIds) {
      const bu = userById.get(bid);
      if (!bu) continue;
      const bPhone = normalizeVnPhoneCanonical(bu.phoneNumber);
      if (bPhone) blockedPhones.add(bPhone);
      if (bu.email) blockedEmails.add(String(bu.email).trim().toLowerCase());
    }
    return [...byKey.values()].filter((g) => {
      if (g.userId && blockedIds.has(String(g.userId))) return false;
      const gPhone = normalizeVnPhoneCanonical(g.phone);
      if (gPhone && blockedPhones.has(gPhone)) return false;
      const gEmail = String(g.email || '').trim().toLowerCase();
      if (gEmail && blockedEmails.has(gEmail)) return false;
      return true;
    });
  }

  return [...byKey.values()];
}

/**
 * Truy vấn & giải mã Hồ sơ Y tế thật từ collection MedicalProfile.
 * Tuyệt đối không bịa đặt nhóm máu 'O+' hay 'Khỏe mạnh' khi người dùng chưa nhập.
 */
async function resolveRealMedicalSnapshot(victimId, userFallback = null) {
  const cleanId = String(victimId || '').trim();
  let medDoc = null;
  if (cleanId) {
    medDoc = await MedicalProfile.findOne({ userId: cleanId }).lean().catch(() => null);
  }
  const decrypted = medDoc ? decryptMedicalPayload(medDoc) : null;

  const normalizeListOrString = (val) => {
    if (Array.isArray(val)) return val.map((v) => String(v || '').trim()).filter(Boolean).join(', ');
    return String(val || '').trim();
  };

  const rawBlood = String(decrypted?.bloodType || medDoc?.bloodType || '').trim();
  const bloodType = rawBlood && rawBlood !== 'UNKNOWN' ? rawBlood : 'Chưa cập nhật';

  const allergies =
    normalizeListOrString(decrypted?.allergies) ||
    normalizeListOrString(decrypted?.allergiesList) ||
    'Chưa ghi nhận';

  const conditions =
    normalizeListOrString(decrypted?.conditions) ||
    normalizeListOrString(decrypted?.medicalConditions) ||
    'Chưa ghi nhận';

  const medications =
    normalizeListOrString(decrypted?.medications) ||
    normalizeListOrString(decrypted?.medicationsList) ||
    'Chưa ghi nhận';

  const notes =
    String(decrypted?.notes || userFallback?.medicalNotes || '').trim() || '';

  const summaryParts = [`Nhóm máu: ${bloodType}`];
  if (allergies !== 'Chưa ghi nhận') summaryParts.push(`Dị ứng: ${allergies}`);
  if (conditions !== 'Chưa ghi nhận') summaryParts.push(`Bệnh nền: ${conditions}`);
  if (medications !== 'Chưa ghi nhận') summaryParts.push(`Thuốc: ${medications}`);
  if (notes) summaryParts.push(`Ghi chú: ${notes}`);

  return {
    bloodType,
    allergies,
    conditions,
    medications,
    notes,
    summary: summaryParts.join(' • '),
  };
}

module.exports = {
  normalizeVnPhoneCanonical,
  getPhoneLookupVariants,
  getPublicWebBaseUrl,
  resolveGuardiansForUser,
  resolveRealMedicalSnapshot,
};
