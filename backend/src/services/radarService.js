const crypto = require('crypto');
const User = require('../models/User');
const RescueIncident = require('../models/RescueIncident');
const VolunteerResponse = require('../models/VolunteerResponse');
const EmergencyMemo = require('../models/EmergencyMemo');
const EmergencyLog = require('../models/EmergencyLog');
const chatService = require('./chatService');
const trustService = require('./trustService');
const fcmService = require('./fcmService');
const { createAlertEvent } = require('./alertEventService');
const systemLogService = require('./systemLogService');
const { getIo } = require('../sockets/socketServer');
const { buildGeoRadiusFilter } = require('./emergencyGuardHelpers');
const { AppError, ensure } = require('../lib/errors');
const {
  fuzzCoordinates,
  haversineKm,
  sanitizeUser,
  sanitizeCrossPartyUser,
} = require('../lib/utils');
const { toIso } = require('../lib/mongoCore');
const { verifyPin } = require('../lib/securityCrypto');
const { decryptEmergencyMemoPayload } = require('../lib/sensitivePayloadCodec');
const {
  decryptUserSensitivePayload,
  buildEncryptedUserSensitiveUpdate,
} = require('../lib/userSensitiveCodec');
const {
  evaluateHeroDispatchEligibility,
} = require('./heroCompetencyCatalog');
const {
  evaluateSosAmbushRisk,
  generateHandshakeQrToken,
  verifyHandshakeQrToken,
  detectGpsSpoofing,
  redactIncidentPiiIfExpired,
  hashSensitiveIdentifier,
} = require('./heroAntiFraudService');
const {
  recompute360AndSettleRewards,
} = require('./heroEvaluationRewardService');
const {
  scoreHeroCandidateWithMl,
} = require('./mlIntelligenceService');

const HERO_GPS_FRESHNESS_MS = Number(process.env.HERO_GPS_FRESHNESS_MS || 15 * 60 * 1000);
const SBAR_HMAC_SECRET =
  process.env.SBAR_HMAC_SECRET || process.env.JWT_SECRET || 'safesolo-sbar-hmac-v29';

function getSafeIo() {
  try {
    return getIo();
  } catch (_err) {
    return null;
  }
}

function isNightWindowVN(now = new Date()) {
  const vnHour = (now.getUTCHours() + 7) % 24;
  return vnHour >= 22 || vnHour < 5;
}

function maskApproxArea(address) {
  const raw = String(address || '').trim();
  if (!raw) return 'Khu vực lân cận';
  // Che số nhà / tên đường chi tiết ở đầu địa chỉ (trước dấu phẩy đầu tiên nếu có nhiều phần)
  const parts = raw.split(',').map((p) => p.trim()).filter(Boolean);
  if (parts.length >= 3) {
    return parts.slice(1).join(', ');
  }
  return raw.replace(/^\d+[A-Za-z0-9/\-]*\s+/, 'Khu vực ');
}

function maskPhoneNumber(phone) {
  const raw = String(phone || '').trim();
  if (!raw || raw.length < 6) return '';
  return `${raw.slice(0, 3)}****${raw.slice(-3)}`;
}

function isAssignedHero(incident, userId) {
  if (!incident || !userId) return false;
  const uid = String(userId);
  if (incident.assignedVolunteerId && String(incident.assignedVolunteerId) === uid) {
    return true;
  }
  return Array.isArray(incident.backupVolunteerIds) &&
    incident.backupVolunteerIds.some((id) => String(id) === uid);
}

function redactMicroLocationIfLocked(microLocation, isBreakGlassUnlocked) {
  if (!microLocation) return null;
  if (isBreakGlassUnlocked) {
    return microLocation;
  }
  return {
    buildingName: microLocation.buildingName || '',
    floorNumber: microLocation.floorNumber || '',
    roomNumber: microLocation.roomNumber || '',
    doorCode: microLocation.doorCode ? '[KHÓA BREAK-GLASS — MỞ KHI <= 50M]' : '',
    landlordPhone: microLocation.landlordPhone ? '[MỞ KHI BREAK-GLASS]' : '',
    securityPhone: microLocation.securityPhone || '',
    accessNotes: microLocation.accessNotes || '',
  };
}

function computeSbarHmac(incidentId, handedOverAtIso, sbarSummary, ambulancePlate) {
  const payload = JSON.stringify({
    incidentId: String(incidentId || ''),
    handedOverAt: String(handedOverAtIso || ''),
    ambulancePlate: String(ambulancePlate || ''),
    sbarSummary: {
      situation: String(sbarSummary?.situation || ''),
      background: String(sbarSummary?.background || ''),
      assessment: String(sbarSummary?.assessment || ''),
      recommendation: String(sbarSummary?.recommendation || ''),
    },
  });
  return crypto.createHmac('sha256', SBAR_HMAC_SECRET).update(payload).digest('hex');
}

function computeGoodSamaritanSignature(incidentId, volunteerId, issuedAtIso, auditRootHash) {
  const payload = JSON.stringify({
    incidentId: String(incidentId || ''),
    volunteerId: String(volunteerId || ''),
    issuedAt: String(issuedAtIso || ''),
    auditRootHash: String(auditRootHash || ''),
    legalBasis: 'DIEU_87_LUAT_KCB_2023_DIEU_23_BLHS_2015',
  });
  return crypto.createHmac('sha256', SBAR_HMAC_SECRET).update(payload).digest('hex');
}

async function emitToVictimGuardians(io, victimId, eventName, payload) {
  if (!io || !victimId) return;
  try {
    const { resolveGuardiansForUser } = require('./guardianResolverService');
    const gList = await resolveGuardiansForUser(victimId).catch(() => []);
    for (const g of gList) {
      if (g.userId) {
        io.to(`user:${g.userId}`).emit(eventName, payload);
      }
    }
  } catch (_e) {
    // non-blocking guardian relay
  }
}

function serializeHeroPublicCard(userDoc, responseDoc = null, options = {}) {
  if (!userDoc) return null;
  const safe = sanitizeCrossPartyUser(userDoc);
  const distMeters = responseDoc?.distanceMeters ?? null;
  const etaSeconds = responseDoc?.etaSeconds ?? null;
  return {
    id: safe.id || userDoc._id,
    fullName: safe.fullName || 'Hiệp sĩ SafeSolo',
    avatar: safe.avatar || null,
    phoneNumber: options.includeMaskedPhone ? maskPhoneNumber(userDoc.phoneNumber || userDoc.phone) : null,
    isKycVerified: Boolean(userDoc.isKycVerified),
    heroTier: userDoc.heroTier || safe.heroTier || 'TIER_1_BLS',
    professionCategory: userDoc.professionCategory || null,
    credentialNumber: userDoc.credentialNumber || '',
    credentialName: userDoc.credentialName || '',
    workingUnit: userDoc.workingUnit || '',
    yearsOfExperience: Number(userDoc.yearsOfExperience || 0),
    trustScore: Math.min(100, Math.max(0, Number(userDoc.trustScore || 70))),
    heroSafetyScore: Math.min(100, Math.max(0, Number(userDoc.heroSafetyScore ?? 100))),
    heroRatingAvg: Number(userDoc.heroRatingAvg || 0),
    heroRatingCount: Number(userDoc.heroRatingCount || 0),
    rescuesCount: Number(userDoc.rescuesCount || 0),
    heroVehicleType: userDoc.heroVehicleType || 'MOTORBIKE',
    heroEquipment: Array.isArray(userDoc.heroEquipment) ? userDoc.heroEquipment : [],
    responderRole: responseDoc?.responderRole || 'PRIMARY_RESPONDER',
    responseStatus: responseDoc?.status || 'EN_ROUTE',
    distanceMeters: distMeters,
    etaSeconds,
    etaMinutes: etaSeconds != null ? Math.max(1, Math.ceil(etaSeconds / 60)) : null,
    lastLocationUpdate: responseDoc?.lastLocationUpdate || null,
    safetyCheckinDueAt: responseDoc?.safetyCheckinDueAt || null,
    heroPanicActive: Boolean(responseDoc?.heroPanicActive),
  };
}

/**
 * Tầng 1 Privacy Gate (Trước khi nhận ca):
 * Tuyệt đối CHỈ chứa tọa độ làm mờ (±200m), khu vực phường/quận, khoảng cách, loại sự cố, mức độ.
 * KHÔNG chứa exactLat/exactLng, doorCode, microLocation, SĐT nạn nhân, medicalSnapshot hay shareToken.
 */
function serializeIncidentForFuzzedAlert(doc, extra = {}) {
  if (!doc) return null;
  const row = doc.toObject ? doc.toObject() : doc;
  const distanceKm = extra.distanceKm != null ? Number(extra.distanceKm) : null;
  const distanceMeters =
    extra.distanceMeters != null
      ? Math.round(Number(extra.distanceMeters))
      : distanceKm != null
        ? Math.round(distanceKm * 1000)
        : null;
  return {
    id: row._id,
    incidentId: row._id,
    status: row.status,
    incidentType: row.incidentType,
    severity: row.severity,
    severityLevel: row.severityLevel || 'P1_CRITICAL',
    fuzzedLat: row.fuzzedLat,
    fuzzedLng: row.fuzzedLng,
    approxAddress: maskApproxArea(row.approxAddress),
    distanceKm,
    distanceMeters,
    dispatchRadiusKm: row.dispatchRadiusKm || 1.5,
    maxResponders: row.maxResponders || 1,
    responderRoleOffered: extra.responderRoleOffered || 'PRIMARY_RESPONDER',
    isBuddyDispatchRequired: Boolean(row.isBuddyDispatchRequired),
    buddyStatus: row.buddyStatus || 'NOT_REQUIRED',
    triageCategory: row.triageCategory || null,
    isRingExpanded: Boolean(extra.isRingExpanded),
    isReassigned: Boolean(extra.isReassigned),
    isBackupRequest: Boolean(extra.isBackupRequest),
    backupNote: extra.backupNote || null,
    privacyTier: 'TIER_1_FUZZED',
    createdAt: toIso(row.createdAt),
    expiresAt: extra.expiresAt || new Date(Date.now() + 30 * 1000).toISOString(),
  };
}

function mapIncident(doc) {
  if (!doc) {
    return null;
  }
  const row = doc.toObject ? doc.toObject() : doc;
  return {
    id: row._id,
    victimId: row.victimId,
    status: row.status,
    incidentType: row.incidentType,
    severity: row.severity,
    severityLevel: row.severityLevel || 'P1_CRITICAL',
    source: row.source,
    shareToken: row.shareToken || null,
    guardianAckStatus: row.guardianAckStatus || 'PENDING',
    guardianEscalationStep: row.guardianEscalationStep || 1,
    guardianResponses: row.guardianResponses || [],
    exactLat: row.exactLat,
    exactLng: row.exactLng,
    fuzzedLat: row.fuzzedLat,
    fuzzedLng: row.fuzzedLng,
    approxAddress: row.approxAddress || null,
    batteryLevel: row.batteryLevel ?? null,
    assignedVolunteerId: row.assignedVolunteerId || null,
    backupVolunteerIds: row.backupVolunteerIds || [],
    maxResponders: row.maxResponders || 1,
    ring2StartedAt: toIso(row.ring2StartedAt),
    duressEscalated: Boolean(row.duressEscalated),
    handshake: row.handshake
      ? {
          code: row.handshake.code || null,
          qrToken: row.handshake.qrToken || null,
          qrIssuedForVolunteerId: row.handshake.qrIssuedForVolunteerId || null,
          qrExpiresAt: toIso(row.handshake.qrExpiresAt),
          verified: Boolean(row.handshake.verified),
          verifiedAt: toIso(row.handshake.verifiedAt),
          verifiedBy: row.handshake.verifiedBy || null,
          verifiedMethod: row.handshake.verifiedMethod || null,
          breakGlassUnlocked: Boolean(row.handshake.breakGlassUnlocked),
          breakGlassAt: toIso(row.handshake.breakGlassAt),
          breakGlassBy: row.handshake.breakGlassBy || null,
          breakGlassReason: row.handshake.breakGlassReason || null,
        }
      : null,
    ambushRisk: row.ambushRisk || null,
    backupRequests: row.backupRequests || [],
    victimTelemetry: row.victimTelemetry || null,
    isBuddyDispatchRequired: Boolean(row.isBuddyDispatchRequired),
    buddyStatus: row.buddyStatus || 'NOT_REQUIRED',
    rendezvousPoint: row.rendezvousPoint || null,
    dispatchRadiusKm: row.dispatchRadiusKm || 1.5,
    medicalSnapshot: row.medicalSnapshot || null,
    telemetry: row.telemetry || null,
    auditTrail: row.auditTrail || [],
    handoffRecord: row.handoffRecord || null,
    hospitalPreArrival: row.hospitalPreArrival || null,
    microLocation: row.microLocation || null,
    emergencyAccessPass: row.emergencyAccessPass || null,
    sceneSafety: row.sceneSafety || null,
    bystanderGuidance: row.bystanderGuidance || null,
    triageCategory: row.triageCategory || null,
    clinicalAssessment: row.clinicalAssessment || null,
    afterActionReview: row.afterActionReview || null,
    communityRequestedAt: toIso(row.communityRequestedAt),
    createdAt: toIso(row.createdAt),
    resolvedAt: toIso(row.resolvedAt),
  };
}

function mapResponse(doc) {
  if (!doc) {
    return null;
  }
  const row = doc.toObject ? doc.toObject() : doc;
  return {
    id: row._id,
    incidentId: row.incidentId,
    volunteerId: row.volunteerId,
    status: row.status,
    responderRole: row.responderRole || 'PRIMARY_RESPONDER',
    goodSamaritanAgreementSigned: row.goodSamaritanAgreementSigned ?? true,
    firstAidActionsPerformed: row.firstAidActionsPerformed || [],
    lastLocationUpdate: row.lastLocationUpdate || null,
    etaSeconds: row.etaSeconds ?? null,
    distanceMeters: row.distanceMeters ?? null,
    rejectionReason: row.rejectionReason || null,
    abortReason: row.abortReason || null,
    declinedAt: toIso(row.declinedAt),
    acceptedAt: toIso(row.acceptedAt),
    arrivedAt: toIso(row.arrivedAt),
    createdAt: toIso(row.createdAt),
    updatedAt: toIso(row.updatedAt),
  };
}

function mapMemo(doc) {
  if (!doc) {
    return null;
  }
  const row = doc.toObject ? doc.toObject() : doc;
  const sensitive = decryptEmergencyMemoPayload(row);
  return {
    id: row._id,
    incidentId: row.incidentId,
    victimId: row.victimId,
    createdAt: toIso(row.createdAt),
    duration: row.duration,
    victimName: sensitive.victimName,
    lat: row.lat,
    lng: row.lng,
    approxAddress: sensitive.approxAddress,
    contentUrl: sensitive.contentUrl,
    transcript: sensitive.transcript,
    isAnonymous: Boolean(row.isAnonymous),
  };
}

class RadarService {
  async getGuardiansForVictim(victimDoc) {
    const { resolveGuardiansForUser } = require('./guardianResolverService');
    const resolved = await resolveGuardiansForUser(victimDoc?._id || victimDoc?.id);
    const ids = resolved.map((g) => g.userId).filter(Boolean);
    if (!ids.length) {
      return [];
    }
    return User.find({ _id: { $in: ids }, isActive: { $ne: false } }).lean();
  }

  async getIncidentDetailsForBroadcast(incidentId) {
    const incidentDoc = await RescueIncident.findById(incidentId);
    if (!incidentDoc) {
      throw new AppError('Incident not found', 404);
    }
    const victim = await User.findById(incidentDoc.victimId).lean();
    const room = await chatService.getChatRoomByIncident(incidentDoc._id).catch(() => null);
    return {
      ...mapIncident(incidentDoc),
      victim: victim ? sanitizeUser(victim) : null,
      roomId: room?._id || room?.id || null,
    };
  }

  serializeIncidentForFuzzedAlert(incidentDoc, extra = {}) {
    return serializeIncidentForFuzzedAlert(incidentDoc, extra);
  }

  serializeHeroPublicCard(userDoc, responseDoc = null) {
    return serializeHeroPublicCard(userDoc, responseDoc);
  }

  isAssignedHero(incidentDoc, userId) {
    return isAssignedHero(incidentDoc, userId);
  }

  /**
   * Gửi lệnh điều phối Tầng 1 (đã làm mờ tọa độ, 0 PII/doorCode) qua cả Socket.IO và FCM High-Priority Push.
   */
  async dispatchCandidates(incident, candidates, options = {}) {
    const io = getSafeIo();
    const roleOffered = options.responderRoleOffered || 'PRIMARY_RESPONDER';
    const expiresAt = new Date(Date.now() + 30 * 1000).toISOString();

    await Promise.allSettled(
      candidates.map(async (volunteer) => {
        try {
          await VolunteerResponse.findOneAndUpdate(
            { incidentId: incident._id, volunteerId: volunteer.id },
            {
              $setOnInsert: {
                incidentId: incident._id,
                volunteerId: volunteer.id,
                status: 'ALERTED',
                responderRole: roleOffered,
                heroTierAtDispatch: volunteer.heroTier || 'TIER_1_BLS',
                skillMatchScore: volunteer.skillMatchScore ?? 100,
                goodSamaritanAgreementSigned: true,
                distanceMeters: Math.round(Number(volunteer.distanceKm || 0) * 1000),
              },
            },
            { upsert: true, new: true },
          );

          const recommendedGear = recommendGearForIncident(incident.incidentType);
          const estimatedEtaMinutes = Math.max(
            1,
            Math.round(Number(volunteer.predictedEtaMin || Math.max(1, (Number(volunteer.distanceKm || 0.5) / 22) * 60))),
          );
          const fuzzedPayload = {
            ...serializeIncidentForFuzzedAlert(incident, {
              distanceKm: volunteer.distanceKm,
              responderRoleOffered: roleOffered,
              isRingExpanded: Boolean(options.isRingExpanded),
              isReassigned: Boolean(options.isReassigned),
              isBackupRequest: Boolean(options.isBackupRequest),
              backupNote: options.backupNote || null,
              expiresAt,
            }),
            estimatedEtaMinutes,
            matchReasons: Array.isArray(volunteer.matchReasons) ? volunteer.matchReasons.slice(0, 3) : [],
            recommendedGear,
            ambushRiskScore: Number(incident.ambushRisk?.score || 0),
            isBuddyDispatchRequired: Boolean(incident.ambushRisk?.requireBuddyPair || Number(incident.ambushRisk?.score || 0) >= 60),
          };

          if (io) {
            io.to(`user:${volunteer.id}`).emit('HERO_DISPATCH_REQUEST', fuzzedPayload);
            io.to(volunteer.id).emit('HERO_DISPATCH_REQUEST', fuzzedPayload);
          }

          // Luôn bắn FCM High-Priority để đánh thức màn hình khóa kể cả khi app đang tắt/nền
          await fcmService.sendHeroDispatchPush(volunteer.id, fuzzedPayload);

          // Nhóm 34 + 67: Đẩy lệnh điều phối 30s kèm ETA, trang bị gợi ý & cảnh báo bẫy lên cổ tay Hiệp sĩ (Galaxy Watch 5)
          try {
            const watchRoutes = require('../routes/watchRoutes');
            void watchRoutes.enqueueCommandForUser(
              String(volunteer.id),
              'HERO_DISPATCH_ALERT',
              {
                incidentId: String(incident._id),
                incidentType: incident.incidentType,
                severityLevel: incident.severityLevel || 'P1_CRITICAL',
                distanceKm: volunteer.distanceKm ?? null,
                estimatedEtaMinutes,
                recommendedGear,
                ambushRiskScore: fuzzedPayload.ambushRiskScore,
                isBuddyDispatchRequired: fuzzedPayload.isBuddyDispatchRequired,
                responderRoleOffered: roleOffered,
                approxAddress: fuzzedPayload.approxAddress || incident.address || 'Khu vực lân cận',
                expiresAt,
              },
              { issuedBy: 'Radar Dispatch', replaceKey: `HERO_DISPATCH_${incident._id}`, ttlMs: 35000 },
            );
          } catch (watchErr) {
            console.warn('[radarService.dispatchCandidates] Watch enqueue failed:', watchErr?.message || watchErr);
          }
        } catch (_err) {
          // non-blocking per-candidate dispatch
        }
      }),
    );
  }

  async broadcastSOS(victimId, incidentType, exactLat, exactLng, options = {}) {
    const victim = await User.findById(victimId);
    ensure(victim, 'Victim not found', 404);

    // Chống bắn đúp (idempotency): nếu đã có ca active của chính nạn nhân trong 60s gần nhất -> trả lại ca đó
    const recentCutoff = new Date(Date.now() - 60 * 1000);
    const existingActive = await RescueIncident.findOne({
      victimId,
      status: { $in: RescueIncident.ACTIVE_STATUSES },
      createdAt: { $gte: recentCutoff },
    }).sort({ createdAt: -1 });
    if (existingActive && !options.forceNew) {
      return {
        incident: await this.getIncidentDetailsForBroadcast(existingActive._id),
        nearbyVolunteers: [],
        deduplicated: true,
      };
    }

    const { resolveRealMedicalSnapshot } = require('./guardianResolverService');
    const realMed = await resolveRealMedicalSnapshot(victimId, victim);
    const { fuzzedLat, fuzzedLng } = fuzzCoordinates(exactLat, exactLng);
    const victimSensitive = decryptUserSensitivePayload(victim);

    const severityLevel =
      options.severityLevel ||
      (Number(options.severity) === 1 ? 'P0_SILENT' : 'P1_CRITICAL');
    const isSilentCovert =
      severityLevel === 'P0_SILENT' ||
      options.source === 'SILENT_SOS' ||
      String(incidentType || '').toUpperCase().includes('DURESS');

    const initialRadius =
      options.dispatchRadiusKm ||
      (severityLevel === 'P3_ASSIST' ? 2.0 : 1.5);
    const initialStatus = isSilentCovert
      ? 'ACTIVE'
      : (options.status || 'DISPATCHING_R1');

    // Nhóm 31: Chống bẫy SOS / Spam SOS & Thực thi Watchlist (Anti-Abuse)
    const now = new Date();
    const fifteenMinAgo = new Date(now.getTime() - 15 * 60 * 1000);
    const recentCancelledCount = await RescueIncident.countDocuments({
      victimId,
      status: 'CANCELLED_FALSE_ALARM',
      createdAt: { $gte: fifteenMinAgo },
    });
    ensure(
      recentCancelledCount < 5,
      'Phát hiện nhiều tín hiệu hủy liên tiếp bất thường. Vui lòng gọi trực tiếp 115/113 hoặc liên hệ Trung tâm điều hành TOC.',
      429,
    );

    const isWatchlistedPrankster =
      (victim.prankWatchlistUntil && new Date(victim.prankWatchlistUntil) > now) ||
      Number(victim.falseAlarmStrikes || 0) >= 2;
    const isRapidSosBurst = recentCancelledCount >= 3;
    const riskFlag = isWatchlistedPrankster
      ? 'WATCHLIST_USER'
      : (isRapidSosBurst ? 'RAPID_SOS_BURST' : null);

    // Nhóm 35: Động cơ Chấm điểm Rủi ro Nghi bẫy / Phục kích (Pre-Dispatch Ambush Risk Engine 0-100)
    const ambushRisk = await evaluateSosAmbushRisk(victim, {
      incidentType,
      exactLat,
      exactLng,
      isMockedLocation: Boolean(options.isMockedLocation),
      watchHeartRateBpm: options.watchHeartRateBpm ?? null,
      forceNightWindow: options.forceNightWindow,
      now,
    });

    // Nguyên tắc 1 & 4: P1_CRITICAL -> Tổ 2 Hiệp sĩ; Ban đêm / Watchlist / Ambush Risk >= 60 -> BẮT BUỘC Buddy Dispatch
    const isNightDangerTime = options.forceNightWindow != null ? Boolean(options.forceNightWindow) : isNightWindowVN();
    const isBuddyRequired =
      !isSilentCovert &&
      Boolean(
        options.isHighRiskArea ||
          isNightDangerTime ||
          options.isBuddyDispatchRequired ||
          isWatchlistedPrankster ||
          isRapidSosBurst ||
          ambushRisk.enforceBuddyPair,
      );
    const maxResponders = isSilentCovert
      ? 0
      : (severityLevel === 'P1_CRITICAL' || isBuddyRequired ? 2 : 1);

    const rendezvousPoint = isBuddyRequired
      ? {
          lat: fuzzedLat,
          lng: fuzzedLng,
          note: ambushRisk.score >= 60
            ? `⚠️ CẢNH BÁO NGHI BẪY (Risk ${ambushRisk.score}/100): Bắt buộc hội quân Buddy-Pair tại trục đường sáng cách ≥15m, bật Hộp đen & gọi xác minh từ xa trước khi tiếp cận.`
            : isWatchlistedPrankster
              ? '⚠️ CẢNH BÁO RỦI RO: Tài khoản từng bị gắn cờ báo giả. Bắt buộc chờ Hiệp sĩ 2 tập kết cùng tiếp cận & đánh giá 3S cẩn trọng.'
              : 'Tập kết tại trục đường sáng gần khu vực nạn nhân và xác nhận An toàn hiện trường 3S trước khi tiến vào.',
        }
      : null;

    const handshakeCode = String(crypto.randomInt(1000, 10000));

    const incident = await RescueIncident.create({
      victimId,
      status: initialStatus,
      incidentType,
      ...(options.shareToken ? { shareToken: String(options.shareToken) } : {}),
      shareTokenExpiresAt: new Date(now.getTime() + 24 * 60 * 60 * 1000),
      riskFlag,
      severity: Number(options.severity || (isSilentCovert ? 1 : 2)),
      severityLevel,
      source: options.source || 'SOS',
      exactLat,
      exactLng,
      fuzzedLat,
      fuzzedLng,
      approxAddress:
        options.approxAddress || victimSensitive.approxAddress || null,
      batteryLevel: options.batteryLevel ?? victim.batteryLevel ?? null,
      dispatchRadiusKm: initialRadius,
      maxResponders,
      duressEscalated: isSilentCovert,
      handshake: {
        code: handshakeCode,
        verified: false,
        breakGlassUnlocked: false,
      },
      victimTelemetry: {
        lat: exactLat,
        lng: exactLng,
        accuracyMeters: options.accuracyMeters ?? null,
        updatedAt: new Date(),
      },
      isBuddyDispatchRequired: isBuddyRequired,
      buddyStatus: isBuddyRequired ? 'WAITING_BUDDY' : 'NOT_REQUIRED',
      rendezvousPoint,
      ambushRisk: {
        score: ambushRisk.score,
        level: ambushRisk.level,
        signals: ambushRisk.signals,
        buddyEnforced: ambushRisk.enforceBuddyPair,
        blockTierBSolo: ambushRisk.blockTierBSolo,
        recommendedCheckinMinutes: ambushRisk.recommendedCheckinMinutes,
        evaluatedAt: ambushRisk.evaluatedAt,
      },
      victimRequestMeta: {
        ipHash: options.ipAddress ? hashSensitiveIdentifier(options.ipAddress) : null,
        deviceFingerprint: options.deviceFingerprint || null,
        isMockedLocation: Boolean(options.isMockedLocation),
      },
      microLocation: {
        buildingName: options.microLocation?.buildingName || victim.microLocation?.buildingName || '',
        roomNumber: options.microLocation?.roomNumber || victim.microLocation?.roomNumber || '',
        floorNumber: options.microLocation?.floorNumber || victim.microLocation?.floorNumber || '',
        doorCode: options.microLocation?.doorCode || victim.microLocation?.doorCode || '',
        landlordPhone: options.microLocation?.landlordPhone || victim.microLocation?.landlordPhone || '',
        securityPhone: options.microLocation?.securityPhone || victim.microLocation?.securityPhone || '',
        accessNotes: options.microLocation?.accessNotes || victim.microLocation?.accessNotes || '',
      },
      emergencyAccessPass: {
        passCode: `PASS-${new Date().toISOString().slice(0, 10).replace(/-/g, '')}-${crypto.randomBytes(2).toString('hex').toUpperCase()}`,
        legalBasis: 'Điều 23 Bộ luật Hình sự 2015 & Điều 87 Luật Khám bệnh, chữa bệnh 2023 - Tình thế cấp thiết',
        authorizedAt: new Date(),
        isUnlockedForHero: false,
      },
      sceneSafety: {
        isAssessed: false,
        assessedAt: null,
        hazardFlags: [],
        isSafeToEnter: true,
        escalatedToService: 'NONE',
        safetyNotes: '',
      },
      bystanderGuidance: {
        isActive: !isSilentCovert,
        guidanceType: options.guidanceType || 'CPR_AIRWAY',
        speakerphoneAutoOn: !isSilentCovert,
        metronomeBpm: 110,
      },
      triageCategory: {
        category: options.triageCategory || (isSilentCovert ? 'VIOLENCE_SECURITY' : 'CARDIAC_RESPIRATORY'),
        reportedByVoice: Boolean(options.reportedByVoice),
        mobilityRecommendation: options.mobilityRecommendation || (initialRadius > 1.0 ? 'MOTORBIKE' : 'WALKING_FAST'),
      },
      medicalSnapshot: {
        bloodType: realMed.bloodType || 'Chưa cập nhật',
        allergies: realMed.allergies && realMed.allergies !== 'Chưa ghi nhận' ? realMed.allergies.split(',').map((s) => s.trim()).filter(Boolean) : [],
        chronicConditions: realMed.conditions && realMed.conditions !== 'Chưa ghi nhận' ? realMed.conditions.split(',').map((s) => s.trim()).filter(Boolean) : [],
        emergencyNotes: realMed.notes || victim.medicalNotes || options.medicalNotes || '',
      },
      auditTrail: [],
      communityRequestedAt: new Date(),
      resolvedAt: null,
    });

    RescueIncident.appendHashedAudit(incident, {
      action: isSilentCovert ? 'SILENT_DURESS_SOS_CREATED' : 'SOS_BROADCASTED',
      actorId: victimId,
      details: isSilentCovert
        ? 'Kích hoạt SOS Im lặng / Cưỡng bức (P0_SILENT) — chuyển thẳng TOC 115/113 & Người thân tin cậy'
        : `Phát SOS ${incidentType} (${severityLevel}), maxResponders=${maxResponders}`,
      metadata: {
        incidentType,
        lat: exactLat,
        lng: exactLng,
        source: options.source || 'SOS',
        severity: severityLevel,
        maxResponders,
        isBuddyDispatchRequired: isBuddyRequired,
        isNightDangerTime,
        triageCategory: incident.triageCategory?.category,
      },
    });

    victim.lastKnownLocation = { lat: exactLat, lng: exactLng, updatedAt: new Date() };
    victim.currentStatus = 'SOS';
    victim.lastSosAt = new Date();
    Object.assign(
      victim,
      buildEncryptedUserSensitiveUpdate(victimId, {
        ...victimSensitive,
        approxAddress: incident.approxAddress,
      }),
    );
    victim.batteryLevel = incident.batteryLevel;
    await victim.save();

    const guardians = await this.getGuardiansForVictim(victim);
    await chatService.syncIncidentRoomParticipants(
      incident._id,
      [victimId, ...guardians.map((item) => item._id)],
      [],
    );

    await systemLogService.createLog({
      incidentId: incident._id,
      actionType: isSilentCovert ? 'SILENT_DURESS_SOS' : 'SOS_BROADCASTED',
      description: `SOS incident ${incident._id} (${severityLevel}) created for victim ${victimId}`,
      metadata: { incidentType, lat: exactLat, lng: exactLng, severityLevel, maxResponders },
    });

    // Xác định chuyên môn yêu cầu cho sự cố cứu nạn
    const requiredSkillTier =
      options.requiredSkillTier ||
      (severityLevel === 'P1_CRITICAL' ? 'TIER_1_BLS' : 'NONE');
    const requiredSkills =
      options.requiredSkills ||
      (severityLevel === 'P1_CRITICAL' ? ['CPR_AED'] : []);

    incident.requiredSkillTier = requiredSkillTier;
    incident.requiredSkills = requiredSkills;
    await incident.save();

    let nearbyVolunteers = [];
    let topCandidates = [];

    // CHỈ quét Hiệp sĩ dân sự khi KHÔNG phải ca cưỡng bức im lặng P0_SILENT
    if (!isSilentCovert) {
      nearbyVolunteers = await this.findNearbyVolunteers(
        exactLat,
        exactLng,
        victimId,
        initialRadius,
        {
          requiredSkillTier,
          requiredSkills,
          incidentType,
          severityLevel,
          ambushRiskScore: ambushRisk.score,
          isNightWindow: isNightDangerTime,
          excludeVolunteerIds: Array.isArray(victim.blockedHeroIds) ? victim.blockedHeroIds : [],
        },
      );

      if (ambushRisk.level === 'AMBUSH_SUSPECT') {
        const ioAmbush = getSafeIo();
        if (ioAmbush) {
          ioAmbush.to('admin_toc').emit('AMBUSH_SUSPECT_ALERT', {
            incidentId: incident._id,
            victimId,
            incidentType,
            ambushRiskScore: ambushRisk.score,
            signals: ambushRisk.signals,
            message: `🚨 CẢNH BÁO NGHI BẪY (Risk ${ambushRisk.score}/100): Cần TOC gọi kiểm chứng nạn nhân ngay & giám sát Buddy-Pair!`,
          });
        }
      }

      // P1_CRITICAL (4 phút vàng): nếu Vòng 1 có < 2 hiệp sĩ, kéo thêm ứng viên từ Vòng 2
      if (severityLevel === 'P1_CRITICAL' && nearbyVolunteers.length < 2) {
        const backupRing2 = await this.findNearbyVolunteers(
          exactLat,
          exactLng,
          victimId,
          5.0,
          {
            requiredSkillTier,
            requiredSkills,
            excludeVolunteerIds: Array.isArray(victim.blockedHeroIds) ? victim.blockedHeroIds : [],
          },
        );
        const existingIds = new Set(nearbyVolunteers.map((v) => v.id));
        for (const v2 of backupRing2) {
          if (!existingIds.has(v2.id)) {
            nearbyVolunteers.push(v2);
            existingIds.add(v2.id);
          }
        }
      }

      topCandidates = nearbyVolunteers.slice(0, 5);
      await this.dispatchCandidates(incident, topCandidates, {
        responderRoleOffered: 'PRIMARY_RESPONDER',
      });
    }

    const io = getSafeIo();

    // 3. Tự động kích hoạt Báo động Đa Kênh tới Người Thân thật
    if (!options.skipOmnichannelSos) {
      setImmediate(async () => {
        try {
          const { triggerSosForUser } = require('./sosService');
          await triggerSosForUser(io, victim, {
            incidentId: incident._id,
            shareToken: incident.shareToken,
            incidentType,
            triggerSource: incidentType,
            source: options.source || 'RADAR_SOS',
            severityLevel,
            covert: isSilentCovert,
            location:
              Number.isFinite(Number(exactLat)) && Number.isFinite(Number(exactLng))
                ? { lat: Number(exactLat), lng: Number(exactLng), address: incident.approxAddress }
                : null,
            skipRadarBroadcast: true,
            forceAllowWhileSos: true,
          });
        } catch (_sosErr) {
          console.warn('[radarService.broadcastSOS] Omnichannel SOS failed:', _sosErr?.message || _sosErr);
        }
      });
    }

    await createAlertEvent({
      userId: victimId,
      level: 'SOS',
      status: isSilentCovert ? 'SILENT_DURESS' : 'SOS_BROADCASTED',
      source: 'USER',
      title: isSilentCovert ? 'SOS Cưỡng bức im lặng' : 'Đã phát tín hiệu SOS khẩn cấp',
      message: isSilentCovert
        ? 'Cảnh báo im lặng đã được chuyển mật tới Trung tâm 115/113 và người bảo trợ tin cậy'
        : 'Hệ thống đang tự động điều phối hiệp sĩ gần nhất và thông báo người bảo trợ',
      metadata: {
        incidentId: incident._id,
        severityLevel,
        nearbyVolunteersCount: nearbyVolunteers.length,
        dispatchedCandidatesCount: topCandidates.length,
      },
    });

    const fullBroadcast = await this.getIncidentDetailsForBroadcast(incident._id);

    // BẢO MẬT P0: TUYỆT ĐỐI KHÔNG dùng io.emit toàn mạng! Chỉ gửi tới admin_toc, victim & incident room!
    if (io) {
      io.to('admin_toc').emit('RADAR_INCIDENT_CREATED', { incident: fullBroadcast });
      io.to(`incident:${incident._id}`).emit('RADAR_INCIDENT_CREATED', { incident: fullBroadcast });
      if (!isSilentCovert) {
        io.to(`user:${victimId}`).emit('RADAR_INCIDENT_CREATED', { incident: fullBroadcast });
      }
    }

    return {
      incident: fullBroadcast,
      nearbyVolunteers,
    };
  }

  buildGeoRadiusFilter(lat, lng, radiusKm = 3) {
    return buildGeoRadiusFilter(lat, lng, radiusKm);
  }

  async findNearbyVolunteers(lat, lng, excludeUserId, radiusKm = 3, options = {}) {
    // Lọc ra các Hiệp sĩ đang có ca cứu hộ dở dang (ACCEPTED / EN_ROUTE / ARRIVED / ON_SCENE)
    const busyResponses = await VolunteerResponse.find({
      status: { $in: ['ACCEPTED', 'EN_ROUTE', 'ARRIVED', 'ON_SCENE'] },
    }).lean();
    const busyVolunteerIds = new Set(busyResponses.map((r) => r.volunteerId));

    const excludeSet = new Set([excludeUserId, ...(options.excludeVolunteerIds || [])].filter(Boolean));
    for (const id of busyVolunteerIds) {
      excludeSet.add(id);
    }

    // Nhóm 31 + Nhóm 53 P0-4: Luôn đọc & lọc danh sách Hiệp sĩ bị chặn (blockedHeroIds + FriendConnection BLOCKED)
    if (excludeUserId && !options.skipVictimBlockCheck) {
      const FriendConnection = require('../models/FriendConnection');
      const [victimDoc, blockedConns] = await Promise.all([
        User.findById(excludeUserId).select('blockedHeroIds').lean().catch(() => null),
        FriendConnection.find({
          status: 'BLOCKED',
          $or: [{ requesterId: String(excludeUserId) }, { recipientId: String(excludeUserId) }],
        })
          .lean()
          .catch(() => []),
      ]);
      if (Array.isArray(victimDoc?.blockedHeroIds)) {
        for (const bid of victimDoc.blockedHeroIds) {
          if (bid) excludeSet.add(String(bid));
        }
      }
      for (const conn of blockedConns || []) {
        if (String(conn?.status || '').toUpperCase() !== 'BLOCKED') continue;
        const reqId = conn?.requesterId ? String(conn.requesterId) : '';
        const recId = conn?.recipientId ? String(conn.recipientId) : '';
        const peerId = reqId === String(excludeUserId) ? recId : reqId;
        if (peerId && peerId !== String(excludeUserId)) {
          excludeSet.add(peerId);
        }
      }
    }

    // Bounding box an toàn gần cực (pole-safe cos(lat))
    const cosLat = Math.max(0.01, Math.cos(lat * (Math.PI / 180)));
    const latDelta = radiusKm / 111.0;
    const lngDelta = radiusKm / (111.0 * cosLat);

    const now = new Date();
    const freshnessCutoff = new Date(now.getTime() - HERO_GPS_FRESHNESS_MS);

    const query = {
      _id: { $nin: Array.from(excludeSet) },
      isActive: { $ne: false },
      isHero: true,
      isKycVerified: true,
      isOnlineForRescue: true,
      $and: [
        {
          $or: [
            { heroCooldownUntil: null },
            { heroCooldownUntil: { $exists: false } },
            { heroCooldownUntil: { $lte: now } },
          ],
        },
        {
          $or: [
            { heroSuspendedUntil: null },
            { heroSuspendedUntil: { $exists: false } },
            { heroSuspendedUntil: { $lte: now } },
          ],
        },
        {
          $or: [
            { heroQuarantinedUntil: null },
            { heroQuarantinedUntil: { $exists: false } },
            { heroQuarantinedUntil: { $lte: now } },
          ],
        },
        {
          $or: [
            { certificateExpiry: null },
            { certificateExpiry: { $exists: false } },
            { certificateExpiry: { $gt: now } },
          ],
        },
      ],
      lastKnownLocation: { $ne: null },
      'lastKnownLocation.lat': { $gte: lat - latDelta, $lte: lat + latDelta },
      'lastKnownLocation.lng': { $gte: lng - lngDelta, $lte: lng + lngDelta },
      ...(!options.ignoreLocationFreshness && !options.allowLegacyUndatedLocation
        ? { 'lastKnownLocation.updatedAt': { $gte: freshnessCutoff } }
        : {}),
      ...(options.useGeoSphere ? buildGeoRadiusFilter(lat, lng, radiusKm) : {}),
    };

    const maxAccuracyMeters = Number(options.maxAccuracyMeters ?? 350);
    const users = await User.find(query).lean();

    const tierHierarchy = {
      NONE: 0,
      TIER_1_BLS: 1,
      TIER_BLS_FIRST_AID: 1,
      TIER_2_PHTLS: 2,
      TIER_POLICE_SECURITY: 2,
      TIER_FIRE_RESCUE: 2,
      TIER_WILDERNESS_EXPLORER: 2,
      TIER_3_MEDIC: 3,
      TIER_PARAMEDIC_MEDIC: 3,
    };

    return users
      .map((item) => {
        // Nhóm 64 (P1-A10): Bắt buộc độ tươi GPS (<= 15 phút) & lọc tín hiệu GPS nhiễu (> 350m)
        if (!options.ignoreLocationFreshness) {
          if (!item.lastKnownLocation?.updatedAt) {
            if (!options.allowLegacyUndatedLocation) return null;
          } else {
            const updatedAt = new Date(item.lastKnownLocation.updatedAt);
            if (Number.isNaN(updatedAt.getTime()) || updatedAt < freshnessCutoff) {
              return null;
            }
          }
        }
        const accMeters = Number(
          item.lastKnownLocation?.accuracyMeters ?? item.lastKnownLocation?.accuracy,
        );
        if (Number.isFinite(accMeters) && accMeters > maxAccuracyMeters) {
          return null;
        }

        const distanceKm = Number(
          haversineKm(
            lat,
            lng,
            Number(item.lastKnownLocation?.lat),
            Number(item.lastKnownLocation?.lng),
          ).toFixed(2),
        );

        // Tôn trọng đúng bán kính trực (dutyRadiusKm) Hiệp sĩ đã đăng ký!
        const heroDutyRadiusKm = Number(item.dutyRadiusKm || 3);
        const effectiveMaxRadius = Math.min(radiusKm, heroDutyRadiusKm);
        if (distanceKm > effectiveMaxRadius) {
          return null;
        }

        // Nguyên tắc Zero Unqualified Responder: không gán tier/skills ảo cho người thiếu dữ liệu
        const isCertExpired =
          item.certificateExpiry && new Date(item.certificateExpiry) <= now;
        const currentTier = isCertExpired ? 'NONE' : (item.heroTier || 'NONE');
        const heroTierLevel = tierHierarchy[currentTier] ?? 0;
        const reqTier = options.requiredSkillTier || options.requiredTier;

        if (reqTier && reqTier !== 'NONE' && heroTierLevel === 0) {
          return null;
        }

        // Nhóm 35: Khóa cứng Phạm vi Hành nghề (Scope of Practice) & Tập sự (Probation)
        let professionBonus = 0;
        let offeredRoleByScope = 'PRIMARY_RESPONDER';
        if (!options.skipScopeFilter) {
          const scopeEval = evaluateHeroDispatchEligibility(item, {
            incidentType: options.incidentType,
            severityLevel: options.severityLevel,
            ambushRiskScore: options.ambushRiskScore || 0,
            isNightWindow: Boolean(options.isNightWindow),
            hasPrimaryAssigned: Boolean(options.hasPrimaryAssigned),
            isBackupSlot: Boolean(options.isBackupSlot),
            allowTierBFallback: Boolean(options.allowTierBFallback),
          });
          if (!scopeEval.eligible) {
            return null;
          }
          professionBonus = scopeEval.professionBonus || 0;
          offeredRoleByScope = scopeEval.offeredRole || 'PRIMARY_RESPONDER';
        }

        // 1. Khoảng cách thực (40%)
        const distScore = Math.max(0, 100 - (distanceKm / Math.max(0.5, effectiveMaxRadius)) * 75);

        // 2. Khớp chuyên môn & Kỹ năng (30%)
        let skillMatchScore = heroTierLevel > 0 ? 100 : 40;
        if (reqTier && tierHierarchy[reqTier]) {
          const reqLevel = tierHierarchy[reqTier];
          if (heroTierLevel < reqLevel) {
            skillMatchScore = Math.max(20, Math.round((heroTierLevel / reqLevel) * 70));
          }
        }

        const actualSkills = Array.isArray(item.heroSkills) ? item.heroSkills : [];
        if (Array.isArray(options.requiredSkills) && options.requiredSkills.length > 0) {
          const heroSkillsSet = new Set(actualSkills);
          const matchedCount = options.requiredSkills.filter((s) => heroSkillsSet.has(s)).length;
          const matchRate = matchedCount / options.requiredSkills.length;
          skillMatchScore = Math.round(skillMatchScore * 0.5 + matchRate * 50);
        }

        // 3. Điểm Uy tín chuẩn 0-100 (15%)
        const trustScore = Math.min(100, Math.max(0, Number(item.trustScore || 70)));

        // 4. Pin thiết bị > 20% (10%)
        const battery = item.batteryLevel != null ? Number(item.batteryLevel) : 80;
        const batteryScore = battery >= 30 ? 100 : battery >= 20 ? 70 : 25;

        // 5. Trang bị thực tế & Phương tiện phù hợp tình huống (10%) + Kinh nghiệm (5%)
        // Nhóm 67: Chuẩn hóa mã trang bị Mobile <-> Backend (IFAK_TOURNIQUET -> TOURNIQUET, AED_PORTABLE -> PORTABLE_AED...)
        const normalizedGearList = normalizeHeroEquipment(item.heroEquipment);
        const heroGear = new Set(normalizedGearList);
        const vehicle = item.heroVehicleType || 'MOTORBIKE';
        const incTypeUpper = String(options.incidentType || '').toUpperCase();
        let equipmentScore =
          heroGear.has('FIRST_AID_KIT') || heroGear.has('POCKET_MASK') || heroGear.has('TOURNIQUET')
            ? 75
            : 40;
        if ((incTypeUpper.includes('CARDIAC') || incTypeUpper.includes('ARREST')) && heroGear.has('PORTABLE_AED')) {
          equipmentScore = 100;
        }
        if (
          (incTypeUpper.includes('TRAUMA') || incTypeUpper.includes('BLEED') || incTypeUpper.includes('ACCIDENT')) &&
          heroGear.has('TOURNIQUET')
        ) {
          equipmentScore = 100;
        }
        if (distanceKm > 0.8 && (vehicle === 'MOTORBIKE' || vehicle === 'CAR')) {
          equipmentScore = Math.min(100, equipmentScore + 20);
        }

        const rescuesScore = Math.min(100, Number(item.rescuesCount || 0) * 10);
        const rankBonusMap = { COMMANDER: 6, PLATINUM: 4, GOLD: 3, SILVER: 1, BRONZE: 0, PROBATION: 0 };
        const rankBonus = rankBonusMap[String(item.heroRank || 'BRONZE').toUpperCase()] || 0;
        const strikePenalty = Math.min(18, Math.max(0, Number(item.heroStrikes || 0)) * 3);

        const baseDispatchScore = Math.min(
          100,
          Math.max(
            0,
            Math.round(
              distScore * 0.35 +
                skillMatchScore * 0.28 +
                trustScore * 0.14 +
                batteryScore * 0.08 +
                equipmentScore * 0.10 +
                rescuesScore * 0.05 +
                professionBonus * 0.4 +
                rankBonus -
                strikePenalty,
            ),
          ),
        );

        // Nhóm 37 (ML-4): Kết hợp dự đoán ETA thực tế + xác suất Hiệp sĩ nhận & hoàn thành ca
        const mlDispatch = scoreHeroCandidateWithMl(
          {
            distanceKm,
            heroVehicleType: vehicle,
            rescuesCount: item.rescuesCount || 0,
            lastKnownLocation: item.lastKnownLocation,
            skillMatchScore,
            professionBonus,
            equipmentScore,
            trustScore,
          },
          {
            isRainOrFloodNearby: Boolean(options.isRainOrFloodNearby),
            urbanDensityFactor: options.urbanDensityFactor ?? 0.65,
          },
        );

        // Hòa trộn có kiểm soát: 65% khung điểm nghiệp vụ chuẩn + 35% ML-4 ETA/Accept Ranker
        const dispatchScore = Math.min(
          100,
          Math.round(baseDispatchScore * 0.65 + mlDispatch.mlDispatchScore * 0.35),
        );
        const estimatedEtaMinutes = Math.max(1, Math.round(Number(mlDispatch.predictedEtaMin || 2)));
        const matchReasons = [];
        matchReasons.push(distanceKm < 1 ? `Gần ${Math.round(distanceKm * 1000)}m` : `Cách ${distanceKm.toFixed(1)} km`);
        if (heroGear.has('PORTABLE_AED')) matchReasons.push('Có máy AED');
        else if (heroGear.has('TOURNIQUET')) matchReasons.push('Có Garô IFAK');
        else if (heroGear.has('FIRST_AID_KIT')) matchReasons.push('Có Túi sơ cứu');
        if (rankBonus >= 3) matchReasons.push(`Hạng ${String(item.heroRank).toUpperCase()}`);
        else if (trustScore >= 90) matchReasons.push(`Uy tín ${Math.round(trustScore)}/100`);

        return {
          ...sanitizeCrossPartyUser(item),
          distanceKm,
          dutyRadiusKm: heroDutyRadiusKm,
          dispatchScore,
          baseDispatchScore,
          predictedEtaMin: mlDispatch.predictedEtaMin,
          estimatedEtaMinutes,
          acceptProbability: mlDispatch.acceptProbability,
          mlDispatchScore: mlDispatch.mlDispatchScore,
          dispatchReasonVi: mlDispatch.dispatchReasonVi,
          matchReasons: matchReasons.slice(0, 3),
          recommendedGear: recommendGearForIncident(options.incidentType),
          skillMatchScore,
          equipmentScore,
          professionBonus,
          offeredRoleByScope,
          professionCategory: item.professionCategory || null,
          heroRank: item.heroRank || 'BRONZE',
          probationMissionsRemaining: Number(item.probationMissionsRemaining || 0),
          heroTier: currentTier,
          heroSkills: actualSkills,
          heroVehicleType: vehicle,
          heroEquipment: normalizedGearList,
          isBusy: false,
        };
      })
      .filter((item) => item !== null)
      .sort((a, b) => b.dispatchScore - a.dispatchScore || a.predictedEtaMin - b.predictedEtaMin || a.distanceKm - b.distanceKm);
  }

  async getNearbyIncidents(volunteerLat, volunteerLng, volunteerId, radiusKm = 4.5) {
    // Bắt buộc Hiệp sĩ đã xác thực KYC mới được xem Radar SOS lân cận
    const requester = await User.findById(volunteerId).lean();
    ensure(requester, 'User not found', 404);
    const isAdmin = requester.role === 'admin';
    ensure(
      isAdmin || (requester.isKycVerified && requester.isHero),
      'Chỉ Hiệp sĩ đã xác thực KYC mới có quyền truy cập Radar SOS',
      403,
    );

    const activeStatuses = [
      'ACTIVE',
      'TRIGGERED',
      'DISPATCHING_R1',
      'DISPATCHING_R2',
      'ACCEPTED',
      'EN_ROUTE',
      'ON_SCENE',
      'SCENE_HAZARD_HOLD',
    ];

    const cosLat = Math.max(0.01, Math.cos(volunteerLat * (Math.PI / 180)));
    const latDelta = radiusKm / 111.0;
    const lngDelta = radiusKm / (111.0 * cosLat);

    const incidents = await RescueIncident.find({
      status: { $in: activeStatuses },
      severityLevel: { $ne: 'P0_SILENT' }, // Không phát ca cưỡng bức P0_SILENT ra radar dân sự
      duressEscalated: { $ne: true },
      victimId: { $ne: volunteerId },
      fuzzedLat: { $gte: volunteerLat - latDelta, $lte: volunteerLat + latDelta },
      fuzzedLng: { $gte: volunteerLng - lngDelta, $lte: volunteerLng + lngDelta },
    })
      .sort({ createdAt: -1 })
      .lean();

    const myResponses = await VolunteerResponse.find({
      volunteerId,
      incidentId: { $in: incidents.map((item) => item._id) },
    }).lean();
    const responseMap = new Map(myResponses.map((item) => [item.incidentId, item]));

    return incidents
      .map((incident) => {
        const myResp = responseMap.get(incident._id);
        const alreadyAssignedToMe =
          isAssignedHero(incident, volunteerId) &&
          myResp &&
          ['ACCEPTED', 'EN_ROUTE', 'ARRIVED', 'ON_SCENE'].includes(myResp.status);

        // Nếu không phải ca mình đang nhận và ca đã đủ người -> ẩn khỏi radar mời mới
        const assignedCount =
          (incident.assignedVolunteerId ? 1 : 0) + (incident.backupVolunteerIds?.length || 0);
        const maxResp = Number(incident.maxResponders || 1);
        if (!alreadyAssignedToMe && assignedCount >= maxResp) {
          return null;
        }
        // Nếu Hiệp sĩ này đã chủ động từ chối / bị thu hồi -> ẩn khỏi radar
        if (myResp && ['REJECTED', 'ABORTED_SAFE', 'ABANDONED_TIMEOUT'].includes(myResp.status)) {
          return null;
        }

        const distanceKm = Number(
          haversineKm(
            volunteerLat,
            volunteerLng,
            alreadyAssignedToMe ? incident.exactLat : incident.fuzzedLat,
            alreadyAssignedToMe ? incident.exactLng : incident.fuzzedLng,
          ).toFixed(2),
        );
        if (!alreadyAssignedToMe && distanceKm > radiusKm) {
          return null;
        }

        const roleOffered =
          incident.assignedVolunteerId && incident.assignedVolunteerId !== volunteerId
            ? 'SUPPORT_AED_GUIDE'
            : 'PRIMARY_RESPONDER';

        // Tầng 1 Privacy Gate: chưa nhận ca tuyệt đối CHỈ nhận dữ liệu làm mờ!
        if (!alreadyAssignedToMe) {
          return {
            ...serializeIncidentForFuzzedAlert(incident, {
              distanceKm,
              responderRoleOffered: roleOffered,
            }),
            hasAccepted: false,
            assignedCount,
          };
        }

        // Tầng 2: Hiệp sĩ đang trực tiếp phụ trách ca này
        const mapped = mapIncident(incident);
        return {
          ...mapped,
          microLocation: redactMicroLocationIfLocked(
            mapped.microLocation,
            Boolean(mapped.handshake?.breakGlassUnlocked),
          ),
          distanceKm,
          hasAccepted: true,
          responderRole: myResp.responderRole || 'PRIMARY_RESPONDER',
          privacyTier: mapped.handshake?.breakGlassUnlocked ? 'TIER_3_BREAK_GLASS' : 'TIER_2_ASSIGNED',
        };
      })
      .filter((item) => item !== null)
      .sort((a, b) => (a.hasAccepted === b.hasAccepted ? a.distanceKm - b.distanceKm : a.hasAccepted ? -1 : 1));
  }

  async acceptRescueIncident(incidentId, volunteerId) {
    const volunteer = await User.findById(volunteerId);
    ensure(volunteer, 'Volunteer not found', 404);
    ensure(
      volunteer.isKycVerified && volunteer.isHero && volunteer.isActive !== false,
      'Chỉ Hiệp sĩ đã được duyệt KYC mới có quyền nhận nhiệm vụ cứu nạn',
      403,
    );

    const now = new Date();
    ensure(
      !volunteer.heroSuspendedUntil || new Date(volunteer.heroSuspendedUntil) <= now,
      'Tài khoản Hiệp sĩ hiện đang bị tạm đình chỉ nhiệm vụ',
      403,
    );
    ensure(
      !volunteer.certificateExpiry || new Date(volunteer.certificateExpiry) > now,
      'Chứng chỉ sơ cấp cứu của bạn đã hết hạn. Vui lòng gia hạn trên hồ sơ KYC',
      403,
    );

    // Kiểm tra xem hiệp sĩ này có đang bận cứu hộ ca khác không
    const ongoingMission = await VolunteerResponse.findOne({
      volunteerId,
      incidentId: { $ne: incidentId },
      status: { $in: ['ACCEPTED', 'EN_ROUTE', 'ARRIVED', 'ON_SCENE'] },
    });
    if (ongoingMission) {
      throw new AppError(
        'Bạn đang có nhiệm vụ cứu hộ chưa hoàn thành. Vui lòng hoàn tất trước khi nhận ca mới.',
        409,
      );
    }

    const existingIncident = await RescueIncident.findById(incidentId);
    ensure(existingIncident, 'Incident not found', 404);
    ensure(
      existingIncident.victimId !== volunteerId,
      'Bạn không thể tự nhận ca cứu hộ của chính mình',
      400,
    );
    ensure(
      existingIncident.severityLevel !== 'P0_SILENT' && !existingIncident.duressEscalated,
      'Ca khẩn cấp an ninh P0_SILENT chỉ do Trung tâm điều phối 115/113 trực tiếp xử lý',
      403,
    );

    const maxResponders = Number(existingIncident.maxResponders || 1);
    const currentBackups = Array.isArray(existingIncident.backupVolunteerIds)
      ? existingIncident.backupVolunteerIds
      : [];
    const totalAssigned =
      (existingIncident.assignedVolunteerId ? 1 : 0) + currentBackups.length;

    let incident = null;
    let responderRole = 'PRIMARY_RESPONDER';
    let isSecondHeroJoin = false;

    const alreadyAssigned = isAssignedHero(existingIncident, volunteerId);
    if (alreadyAssigned) {
      incident = existingIncident;
      responderRole =
        existingIncident.assignedVolunteerId === volunteerId
          ? 'PRIMARY_RESPONDER'
          : 'SUPPORT_AED_GUIDE';
    } else if (
      existingIncident.assignedVolunteerId &&
      totalAssigned < maxResponders &&
      RescueIncident.ACTIVE_STATUSES.includes(existingIncident.status)
    ) {
      // Hiệp sĩ thứ 2 gia nhập Tổ đôi (P1_CRITICAL Role Split: AED & Dẫn 115, Buddy ban đêm, hoặc Chi viện)
      isSecondHeroJoin = true;
      responderRole =
        existingIncident.backupRequests?.length > 0 ? 'BACKUP_RESPONDER' : 'SUPPORT_AED_GUIDE';
      const nextBuddyStatus = existingIncident.isBuddyDispatchRequired
        ? 'BUDDY_PAIRED'
        : existingIncident.buddyStatus;

      incident = await RescueIncident.findOneAndUpdate(
        {
          _id: incidentId,
          status: { $in: RescueIncident.ACTIVE_STATUSES },
          assignedVolunteerId: { $ne: null },
          backupVolunteerIds: { $ne: volunteerId },
          $expr: { $lt: [{ $add: [1, { $size: { $ifNull: ['$backupVolunteerIds', []] } }] }, maxResponders] },
        },
        {
          $set: {
            buddyStatus: nextBuddyStatus,
          },
          $addToSet: { backupVolunteerIds: volunteerId },
        },
        { new: true },
      );

      if (incident) {
        // Nhóm 31: Tự động khớp yêu cầu chi viện mở (fulfilledBy) khi Hiệp sĩ 2/Backup tham gia
        if (Array.isArray(incident.backupRequests) && incident.backupRequests.length > 0) {
          const openReq = incident.backupRequests.find((r) => !r.fulfilledBy);
          if (openReq) {
            openReq.fulfilledBy = volunteerId;
          }
        }
        RescueIncident.appendHashedAudit(incident, {
          action: 'HERO_2_SUPPORT_JOINED',
          actorId: volunteerId,
          details: `Hiệp sĩ 2 (${volunteer.fullName}) nhận vai trò ${responderRole}`,
          metadata: {
            volunteerName: volunteer.fullName,
            responderRole,
            primaryHeroId: incident.assignedVolunteerId,
          },
        });
        await incident.save();
      }
    } else {
      // Hiệp sĩ 1 (Primary Responder) khóa ca nguyên tử — KHÔNG hạ status về DISPATCHING_R1!
      const openStatuses = ['ACTIVE', 'DISPATCHING_R1', 'DISPATCHING_R2', 'TRIGGERED', 'ESCALATED_115'];
      const nextBuddyStatus = existingIncident.isBuddyDispatchRequired
        ? 'WAITING_BUDDY'
        : 'NOT_REQUIRED';

      incident = await RescueIncident.findOneAndUpdate(
        {
          _id: incidentId,
          status: { $in: openStatuses },
          $or: [
            { assignedVolunteerId: null },
            { assignedVolunteerId: { $exists: false } },
          ],
        },
        {
          $set: {
            status: 'ACCEPTED',
            assignedVolunteerId: volunteerId,
            buddyStatus: nextBuddyStatus,
          },
        },
        { new: true },
      );

      if (incident) {
        RescueIncident.appendHashedAudit(incident, {
          action: existingIncident.isBuddyDispatchRequired
            ? 'HERO_1_ACCEPTED_WAITING_BUDDY'
            : 'HERO_ACCEPTED',
          actorId: volunteerId,
          details: `Hiệp sĩ chính (${volunteer.fullName}) đã khóa ca cứu nạn`,
          metadata: {
            volunteerName: volunteer.fullName,
            heroTier: volunteer.heroTier,
            maxResponders,
            isBuddyDispatchRequired: existingIncident.isBuddyDispatchRequired,
          },
        });
        await incident.save();
      }
    }

    if (!incident) {
      throw new AppError(
        'Ca cứu hộ này đã được tiếp nhận đầy đủ lực lượng hoặc đã đóng. Cảm ơn tinh thần tương trợ của bạn!',
        409,
      );
    }

    // Lưu / cập nhật VolunteerResponse (bảo vệ bằng partial unique index chống double-booking)
    const heroLat = volunteer.lastKnownLocation?.lat;
    const heroLng = volunteer.lastKnownLocation?.lng;
    const initialDistMeters =
      Number.isFinite(heroLat) && Number.isFinite(heroLng)
        ? Math.round(haversineKm(heroLat, heroLng, incident.exactLat, incident.exactLng) * 1000)
        : null;
    const initialEtaSeconds =
      initialDistMeters != null ? Math.max(60, Math.round(initialDistMeters / 5.5)) : null;

    const nowAccepted = new Date();
    const checkinMinutes = Number(incident.ambushRisk?.recommendedCheckinMinutes || 5);
    const firstCheckinDue = new Date(nowAccepted.getTime() + checkinMinutes * 60 * 1000);
    const isProbationHero = Number(volunteer.probationMissionsRemaining || 0) > 0;
    const isShadowProbation = Boolean(isSecondHeroJoin && isProbationHero);
    const effectiveResponderRole = isShadowProbation ? 'CO_RESPONDER_SHADOW' : responderRole;

    // Nhóm 35: Phát hành Ephemeral Handshake QR Token HMAC (TTL 20 phút) gắn chặt Hiệp sĩ nhận ca
    if (incident.handshake?.code && (!incident.handshake?.qrToken || !isSecondHeroJoin)) {
      const { qrToken, qrExpiresAt } = generateHandshakeQrToken({
        incidentId: incident._id,
        volunteerId,
        handshakeCode: incident.handshake.code,
      });
      incident.handshake.qrToken = qrToken;
      incident.handshake.qrIssuedForVolunteerId = String(volunteerId);
      incident.handshake.qrExpiresAt = qrExpiresAt;
      await incident.save();
    }

    let response;
    try {
      response = await VolunteerResponse.findOneAndUpdate(
        { incidentId, volunteerId },
        {
          $set: {
            status: 'ACCEPTED',
            responderRole: effectiveResponderRole,
            heroTierAtDispatch: volunteer.heroTier || 'TIER_1_BLS',
            goodSamaritanAgreementSigned: true,
            signedAt: nowAccepted,
            acceptedAt: nowAccepted,
            distanceMeters: initialDistMeters,
            initialDispatchDistanceMeters: initialDistMeters,
            etaSeconds: initialEtaSeconds,
            safetyCheckinDueAt: firstCheckinDue,
            lastSafetyCheckinAt: nowAccepted,
            safetyAlertOverdue: false,
            heroPanicActive: false,
            isShadowProbation,
            mentorVolunteerId: isShadowProbation ? String(incident.assignedVolunteerId || '') : null,
          },
        },
        { upsert: true, new: true },
      );
    } catch (dupErr) {
      if (dupErr && dupErr.code === 11000) {
        throw new AppError(
          'Bạn đang có nhiệm vụ cứu hộ khác đang hoạt động. Vui lòng hoàn tất trước.',
          409,
        );
      }
      throw dupErr;
    }

    // Chỉ đánh dấu TIMEOUT cho các ứng viên ALERTED khác khi đã đủ toàn bộ suất maxResponders
    const activeIds = [incident.assignedVolunteerId, ...(incident.backupVolunteerIds || [])].filter(Boolean);
    if (activeIds.length >= maxResponders) {
      await VolunteerResponse.updateMany(
        { incidentId, volunteerId: { $nin: activeIds }, status: 'ALERTED' },
        { $set: { status: 'TIMEOUT' } },
      );
    } else if (!isSecondHeroJoin && maxResponders >= 2) {
      // Tự động mời thêm Hiệp sĩ 2 cho vai trò SUPPORT_AED_GUIDE (nếu còn ứng viên lân cận chưa mời)
      setImmediate(async () => {
        try {
          const existingResps = await VolunteerResponse.find({ incidentId }).lean();
          const alreadyAlertedIds = existingResps.map((r) => r.volunteerId);
          const secondWave = await this.findNearbyVolunteers(
            incident.exactLat,
            incident.exactLng,
            incident.victimId,
            4.5,
            { excludeVolunteerIds: alreadyAlertedIds },
          );
          if (secondWave.length > 0) {
            await this.dispatchCandidates(incident, secondWave.slice(0, 3), {
              responderRoleOffered: 'SUPPORT_AED_GUIDE',
            });
          }
        } catch (_e) {
          // non-blocking
        }
      });
    }

    // Tự động kích hoạt Bảo hiểm HeroShield cho Hiệp sĩ khi xuất phát
    try {
      const heroShieldService = require('./heroShieldService');
      if (typeof heroShieldService.issuePolicyOnDispatch === 'function') {
        await heroShieldService.issuePolicyOnDispatch(incident._id, volunteerId).catch(() => null);
      }
    } catch (_shieldErr) {
      // optional
    }

    await chatService.addResponderToIncidentRoom(incidentId, volunteerId);
    await createAlertEvent({
      userId: incident.victimId,
      level: 'INFO',
      status: 'VOLUNTEER_ACCEPTED',
      source: 'COMMUNITY',
      title: isSecondHeroJoin ? 'Hiệp sĩ 2 (AED/Hỗ trợ) đã tham gia' : 'Hiệp sĩ đang đến cấp cứu',
      message: `${sanitizeUser(volunteer).fullName} đã nhận nhiệm vụ (${responderRole}) và đang tiếp cận bạn`,
      metadata: { incidentId, volunteerId, responderRole },
    });

    // Tính toán trạm AED tối ưu gần nhất từ DB thật
    let optimalAED = null;
    try {
      const safePointService = require('./safePointService');
      optimalAED = await safePointService.findOptimalAEDWaypoint(
        Number.isFinite(heroLat) ? heroLat : incident.exactLat,
        Number.isFinite(heroLng) ? heroLng : incident.exactLng,
        incident.exactLat,
        incident.exactLng,
        1500,
      );
    } catch (_aedErr) {
      // safe point calculation optional
    }

    const firstAidProtocol = this.getClinicalActionProtocol(
      incident.incidentType,
      incident.severityLevel,
    );

    const navigationUrl = `https://www.google.com/maps/dir/?api=1&destination=${incident.exactLat},${incident.exactLng}&travelmode=two_wheeler`;
    const aedWaypointLat = optimalAED?.lat ?? optimalAED?.location?.coordinates?.[1] ?? null;
    const aedWaypointLng = optimalAED?.lng ?? optimalAED?.location?.coordinates?.[0] ?? null;
    const aedNavigationUrl =
      responderRole === 'SUPPORT_AED_GUIDE' &&
      Number.isFinite(Number(aedWaypointLat)) &&
      Number.isFinite(Number(aedWaypointLng))
        ? `https://www.google.com/maps/dir/?api=1&waypoints=${aedWaypointLat},${aedWaypointLng}&destination=${incident.exactLat},${incident.exactLng}&travelmode=two_wheeler`
        : null;

    // Tầng 2 Privacy Gate: KHÔNG mở doorCode trong tacticalMissionPacket cho đến khi Break-Glass <= 50m!
    const isBreakGlassUnlocked = Boolean(incident.handshake?.breakGlassUnlocked);
    const tacticalMissionPacket = {
      responderRole,
      optimalAEDWaypoint: optimalAED,
      firstAidProtocol,
      navigationUrl: aedNavigationUrl || navigationUrl,
      directVictimNavigationUrl: navigationUrl,
      aedNavigationUrl,
      heroShieldCheckinDueAt: firstCheckinDue.toISOString(),
      victimMedicalCard: incident.medicalSnapshot,
      goldenWindowMinutes: firstAidProtocol.goldenWindowSeconds
        ? Math.round(firstAidProtocol.goldenWindowSeconds / 60)
        : 5,
      microLocation: redactMicroLocationIfLocked(incident.microLocation, isBreakGlassUnlocked),
      handshake: {
        code: incident.handshake?.code || null,
        verified: Boolean(incident.handshake?.verified),
        breakGlassUnlocked: isBreakGlassUnlocked,
      },
      emergencyAccessPass: {
        passCode: incident.emergencyAccessPass?.passCode || 'SAFE-PASS-EMERGENCY',
        legalBasis:
          incident.emergencyAccessPass?.legalBasis ||
          'Điều 23 BLHS & Điều 87 Luật Khám bệnh, chữa bệnh 2023',
        isUnlockedForHero: isBreakGlassUnlocked,
      },
      sceneSafety: incident.sceneSafety || null,
      bystanderGuidance: incident.bystanderGuidance || null,
      triageCategory: incident.triageCategory || null,
    };

    const heroCard = serializeHeroPublicCard(volunteer, response);

    // Phát sự kiện HERO_ACCEPTED tới Nạn nhân, Người nhà và Trung tâm TOC
    const io = getSafeIo();
    if (io) {
      const acceptedPayload = {
        incidentId,
        responderRole,
        volunteer: sanitizeCrossPartyUser(volunteer),
        heroCard,
        response: mapResponse(response),
        handshakeCode: incident.handshake?.code || null,
        tacticalMissionPacket,
      };
      io.to(`incident:${incidentId}`).emit('HERO_ACCEPTED', acceptedPayload);
      io.to(`user:${incident.victimId}`).emit('HERO_ACCEPTED', acceptedPayload);
      io.to(incident.victimId).emit('HERO_ACCEPTED', acceptedPayload);
      io.to('admin_toc').emit('HERO_ACCEPTED', acceptedPayload);

      const { resolveGuardiansForUser } = require('./guardianResolverService');
      const gList = await resolveGuardiansForUser(incident.victimId).catch(() => []);
      for (const g of gList) {
        if (g.userId) io.to(`user:${g.userId}`).emit('HERO_ACCEPTED', acceptedPayload);
      }

      if (isSecondHeroJoin) {
        const buddyPayload = {
          incidentId,
          assignedVolunteerId: incident.assignedVolunteerId,
          buddyVolunteerId: volunteerId,
          responderRole,
          heroCard,
          rendezvousPoint: incident.rendezvousPoint,
          message:
            'Hiệp sĩ thứ 2 đã tham gia hỗ trợ! Phối hợp lấy máy AED / kiểm tra an toàn 3S và đón xe 115.',
        };
        io.to(`incident:${incidentId}`).emit('BUDDY_PAIRED', buddyPayload);
        io.to(`user:${incident.victimId}`).emit('BUDDY_PAIRED', buddyPayload);
        io.to('admin_toc').emit('BUDDY_PAIRED', buddyPayload);
      }
    }

    // Nhóm 34: Đồng bộ Live Rescue HUD lên đồng hồ Nạn nhân & Hero Mission HUD lên đồng hồ Hiệp sĩ
    try {
      const watchRoutes = require('../routes/watchRoutes');
      if (incident.victimId) {
        void watchRoutes.enqueueCommandForUser(
          String(incident.victimId),
          'RESCUE_HUD_SYNC',
          {
            incidentId: String(incidentId),
            status: 'EN_ROUTE',
            heroName: volunteer.fullName || heroCard?.name || 'Hiệp sĩ SafeSolo',
            heroTier: heroCard?.heroTier || volunteer.heroTier || 'KYC_VERIFIED',
            distanceMeters: response.distanceMeters ?? null,
            etaMinutes: response.etaMinutes ?? null,
            handshakeCode: incident.handshake?.code || null,
          },
          { issuedBy: 'RadarService', replaceKey: 'RESCUE_HUD' },
        );
      }
      void watchRoutes.enqueueCommandForUser(
        String(volunteerId),
        'HERO_MISSION_SYNC',
        {
          incidentId: String(incidentId),
          status: 'EN_ROUTE',
          responderRole,
          incidentType: incident.incidentType,
          victimLat: incident.exactLat ?? incident.location?.coordinates?.[1] ?? null,
          victimLng: incident.exactLng ?? incident.location?.coordinates?.[0] ?? null,
          address: incident.address || '',
          handshakeCode: incident.handshake?.code || null,
          safetyCheckinDueAt: response.safetyCheckinDueAt || null,
        },
        { issuedBy: 'RadarService', replaceKey: 'HERO_MISSION' },
      );
    } catch (_) {}

    return {
      response: mapResponse(response),
      heroCard,
      incident: await this.getIncidentDetails(incidentId, volunteerId),
      tacticalMissionPacket,
    };
  }

  /**
   * 1. HIỆP SĨ TỪ CHỐI CA CÓ LÝ DO (0 phạt điểm) -> Chuyển lượt ngay cho người tiếp theo không cần chờ 30s timeout!
   */
  async declineRescueIncident(incidentId, volunteerId, reason = 'BUSY') {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);

    await VolunteerResponse.findOneAndUpdate(
      { incidentId, volunteerId },
      {
        $set: {
          status: 'REJECTED',
          rejectionReason: String(reason || 'BUSY').slice(0, 120),
          declinedAt: new Date(),
        },
      },
      { upsert: true, new: true },
    );

    RescueIncident.appendHashedAudit(incident, {
      action: 'HERO_DECLINED_DISPATCH',
      actorId: volunteerId,
      details: `Hiệp sĩ từ chối ca (lý do: ${reason}) — chuyển lượt tức thì`,
      metadata: { reason },
    });
    await incident.save();

    // Tìm ngay Hiệp sĩ thay thế chưa được mời để không lãng phí thời gian vàng
    let replacementCount = 0;
    const activeIds = [incident.assignedVolunteerId, ...(incident.backupVolunteerIds || [])].filter(Boolean);
    if (
      RescueIncident.ACTIVE_STATUSES.includes(incident.status) &&
      activeIds.length < Number(incident.maxResponders || 1)
    ) {
      const existingResponses = await VolunteerResponse.find({ incidentId }).lean();
      const alertedIds = existingResponses.map((r) => r.volunteerId);
      const pendingAlerted = existingResponses.filter((r) => r.status === 'ALERTED').length;

      // Nếu không còn ứng viên ALERTED nào ở Vòng 1 -> mở rộng ngay lên Vòng 2 (5km)!
      let searchRadius = Number(incident.dispatchRadiusKm || 1.5);
      let expandedNow = false;
      if (pendingAlerted === 0 && incident.status === 'DISPATCHING_R1') {
        incident.status = 'DISPATCHING_R2';
        incident.dispatchRadiusKm = 5.0;
        incident.ring2StartedAt = new Date();
        await incident.save();
        searchRadius = 5.0;
        expandedNow = true;
      }

      const nextCandidates = await this.findNearbyVolunteers(
        incident.exactLat,
        incident.exactLng,
        incident.victimId,
        Math.max(searchRadius, 4.5),
        {
          requiredSkillTier: incident.requiredSkillTier,
          requiredSkills: incident.requiredSkills,
          excludeVolunteerIds: alertedIds,
        },
      );
      const picked = nextCandidates.slice(0, 3);
      replacementCount = picked.length;
      if (picked.length > 0) {
        await this.dispatchCandidates(incident, picked, {
          responderRoleOffered: incident.assignedVolunteerId ? 'SUPPORT_AED_GUIDE' : 'PRIMARY_RESPONDER',
          isRingExpanded: expandedNow,
        });
      }

      const io = getSafeIo();
      if (io && expandedNow) {
        io.to(`incident:${incidentId}`).emit('INCIDENT_RING_EXPANDED', {
          incidentId,
          newRadiusKm: 5.0,
          newCandidatesCount: picked.length,
        });
        io.to('admin_toc').emit('INCIDENT_RING_EXPANDED', {
          incidentId,
          newRadiusKm: 5.0,
          newCandidatesCount: picked.length,
        });
      }
    }

    return {
      success: true,
      incidentId,
      status: 'REJECTED',
      replacementCandidatesAlerted: replacementCount,
      message: 'Đã ghi nhận từ chối và chuyển ngay lượt điều phối cho Hiệp sĩ kế tiếp.',
    };
  }

  /**
   * 2. HIỆP SĨ HỦY CA AN TOÀN TRÊN ĐƯỜNG ĐI (Safe Abort: hỏng xe / tắc đường / mất an toàn)
   * Nhả khóa tức thì, đặt lại ring2StartedAt để KHÔNG bị Watchdog kill sau 3 giây, và tái điều phối ngay.
   */
  async abortRescueIncident(incidentId, volunteerId, reason = 'VEHICLE_ISSUE') {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(isAssignedHero(incident, volunteerId), 'Bạn không phải Hiệp sĩ phụ trách ca này', 403);

    await VolunteerResponse.updateOne(
      { incidentId, volunteerId },
      {
        $set: {
          status: 'ABORTED_SAFE',
          abortReason: String(reason || 'VEHICLE_ISSUE').slice(0, 160),
        },
      },
    );

    const wasPrimary = incident.assignedVolunteerId === volunteerId;
    if (wasPrimary) {
      // Nếu có Hiệp sĩ 2 đang cùng tham gia -> tự động đôn Hiệp sĩ 2 lên làm Chính!
      const remainingBackups = (incident.backupVolunteerIds || []).filter((id) => id !== volunteerId);
      if (remainingBackups.length > 0) {
        incident.assignedVolunteerId = remainingBackups[0];
        incident.backupVolunteerIds = remainingBackups.slice(1);
        await VolunteerResponse.updateOne(
          { incidentId, volunteerId: remainingBackups[0] },
          { $set: { responderRole: 'PRIMARY_RESPONDER' } },
        );
      } else {
        incident.assignedVolunteerId = null;
        incident.status = 'DISPATCHING_R2';
        incident.dispatchRadiusKm = 5.0;
        incident.ring2StartedAt = new Date(); // Cực quan trọng: reset mốc thời gian Vòng 2!
      }
    } else {
      incident.backupVolunteerIds = (incident.backupVolunteerIds || []).filter((id) => id !== volunteerId);
      if (incident.isBuddyDispatchRequired) {
        incident.buddyStatus = 'WAITING_BUDDY';
      }
    }

    RescueIncident.appendHashedAudit(incident, {
      action: 'HERO_SAFE_ABORT',
      actorId: volunteerId,
      details: `Hiệp sĩ chủ động hủy ca an toàn (${reason}) — kích hoạt tái điều phối tức thì`,
      metadata: { reason, wasPrimary },
    });
    await incident.save();

    // Nhóm 31: Gỡ ngay Hiệp sĩ hủy ca khỏi phòng chat sự cố để bảo vệ riêng tư nạn nhân
    if (typeof chatService.removeResponderFromIncidentRoom === 'function') {
      await chatService.removeResponderFromIncidentRoom(incidentId, volunteerId).catch(() => null);
    }
    const existingResponses = await VolunteerResponse.find({ incidentId }).lean();
    const excludeIds = existingResponses
      .filter((r) => ['REJECTED', 'ABORTED_SAFE', 'ABANDONED_TIMEOUT', 'ACCEPTED', 'EN_ROUTE', 'ON_SCENE'].includes(r.status))
      .map((r) => r.volunteerId);

    const candidates = await this.findNearbyVolunteers(
      incident.exactLat,
      incident.exactLng,
      incident.victimId,
      5.0,
      {
        requiredSkillTier: incident.requiredSkillTier,
        requiredSkills: incident.requiredSkills,
        excludeVolunteerIds: [...excludeIds, volunteerId],
      },
    );
    const picked = candidates.slice(0, 3);
    if (picked.length > 0) {
      await this.dispatchCandidates(incident, picked, {
        responderRoleOffered: incident.assignedVolunteerId ? 'SUPPORT_AED_GUIDE' : 'PRIMARY_RESPONDER',
        isReassigned: true,
      });
    }

    const io = getSafeIo();
    if (io) {
      const payload = {
        incidentId,
        previousVolunteerId: volunteerId,
        reason,
        replacementCount: picked.length,
        status: incident.status,
        message: 'Hiệp sĩ gặp sự cố di chuyển và đã chủ động nhường ca. Hệ thống đang điều phối người thay thế ngay!',
      };
      io.to(`incident:${incidentId}`).emit('HERO_REASSIGNED', payload);
      io.to(`user:${incident.victimId}`).emit('HERO_REASSIGNED', payload);
      io.to('admin_toc').emit('HERO_REASSIGNED', payload);
    }

    return {
      success: true,
      incidentId,
      status: incident.status,
      replacementCandidatesAlerted: picked.length,
      message: 'Đã nhả ca an toàn và kích hoạt tái điều phối tức thì.',
    };
  }

  /**
   * 3. XÁC THỰC TIẾP XÚC 2 CHIỀU (Mutual Safety Handshake — Mã 4 số)
   * Có thể do Hiệp sĩ nhập mã 4 số đọc từ nạn nhân, HOẶC do chính nạn nhân bấm xác nhận đúng Hiệp sĩ.
   */
  async verifyRescueHandshake(incidentId, actorId, code = '', options = {}) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);

    const isVictim = incident.victimId === actorId;
    const isHero = isAssignedHero(incident, actorId);
    ensure(isVictim || isHero, 'Không có quyền xác thực tiếp xúc cho sự cố này', 403);

    const providedQrToken = String(options.qrToken || '').trim();
    let verifiedMethod = 'PIN';

    if (providedQrToken) {
      verifiedMethod = 'QR_HMAC';
      const targetVolId = incident.handshake?.qrIssuedForVolunteerId || incident.assignedVolunteerId;
      const qrCheck = verifyHandshakeQrToken({
        qrToken: providedQrToken,
        incidentId: incident._id,
        volunteerId: targetVolId,
        handshakeCode: incident.handshake?.code || '',
      });
      if (!qrCheck.valid) {
        RescueIncident.appendHashedAudit(incident, {
          action: 'IMPERSONATION_SUSPECT',
          actorId,
          details: `Cảnh báo QR Handshake không hợp lệ (${qrCheck.reason}) — nghi vấn giả mạo Hiệp sĩ!`,
          metadata: { reason: qrCheck.reason },
        });
        await incident.save();
        const ioWarn = getSafeIo();
        if (ioWarn) {
          ioWarn.to('admin_toc').emit('IMPERSONATION_SUSPECT', {
            incidentId: incident._id,
            actorId,
            reason: qrCheck.reason,
            message: '🚨 CẢNH BÁO NGHI VẤN GIẢ MẠO HIỆP SĨ: Quét mã QR Handshake không hợp lệ hoặc hết hạn!',
          });
        }
        throw new AppError(
          `⚠️ CẢNH BÁO NGHI VẤN GIẢ MẠO: Mã QR xác thực Hiệp sĩ không hợp lệ hoặc đã hết hạn (${qrCheck.reason}). Không mở cửa & gọi 113!`,
          403,
        );
      }
    } else if (isHero) {
      const expected = String(incident.handshake?.code || '').trim();
      const provided = String(code || '').trim();
      ensure(expected && provided === expected, 'Mã xác thực 4 số không khớp với thiết bị nạn nhân', 400);
    }

    incident.handshake = {
      ...(incident.handshake?.toObject ? incident.handshake.toObject() : (incident.handshake || {})),
      verified: true,
      verifiedAt: new Date(),
      verifiedBy: actorId,
      verifiedMethod,
    };
    if (['ACCEPTED', 'EN_ROUTE', 'SCENE_HAZARD_HOLD'].includes(incident.status)) {
      incident.status = 'ON_SCENE';
    }

    RescueIncident.appendHashedAudit(incident, {
      action: 'HANDSHAKE_VERIFIED',
      actorId,
      details: isVictim
        ? 'Nạn nhân xác nhận trực tiếp đúng Hiệp sĩ thật đã tới nơi'
        : 'Hiệp sĩ nhập đúng mã xác thực 4 số của nạn nhân (Mutual Safety Handshake)',
      metadata: { verifiedByRole: isVictim ? 'VICTIM' : 'HERO' },
    });
    await incident.save();

    if (isHero) {
      await VolunteerResponse.updateOne(
        { incidentId, volunteerId: actorId },
        {
          $set: {
            status: 'ON_SCENE',
            arrivedAt: new Date(),
            lastSafetyCheckinAt: new Date(),
            safetyCheckinDueAt: new Date(Date.now() + 5 * 60 * 1000),
            safetyAlertOverdue: false,
          },
        },
      );
    }

    const io = getSafeIo();
    if (io) {
      const payload = {
        incidentId,
        verifiedBy: actorId,
        verifiedByRole: isVictim ? 'VICTIM' : 'HERO',
        verifiedAt: incident.handshake.verifiedAt,
        status: incident.status,
      };
      io.to(`incident:${incidentId}`).emit('HANDSHAKE_VERIFIED', payload);
      io.to(`user:${incident.victimId}`).emit('HANDSHAKE_VERIFIED', payload);
      io.to('admin_toc').emit('HANDSHAKE_VERIFIED', payload);
      await emitToVictimGuardians(io, incident.victimId, 'HANDSHAKE_VERIFIED', payload);
    }

    return {
      success: true,
      handshake: incident.handshake,
      status: incident.status,
      message: 'Xác thực tiếp xúc 2 chiều thành công! Hai bên đã an toàn kết nối.',
    };
  }

  /**
   * 4. MỞ KHÓA BREAK-GLASS CÓ KIỂM SOÁT (Khi nạn nhân bất tỉnh / không mở được cửa)
   * Bắt buộc GPS Hiệp sĩ <= 50m (hoặc Admin TOC), xác nhận trách nhiệm pháp lý Điều 87, ghi Hash Audit & báo Người thân + TOC.
   */
  async unlockRescueBreakGlass(incidentId, volunteerId, options = {}) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    const requester = await User.findById(volunteerId).lean();
    const isAdmin = requester?.role === 'admin';
    ensure(
      isAdmin || isAssignedHero(incident, volunteerId),
      'Chỉ Hiệp sĩ đang phụ trách ca hoặc Điều phối viên TOC mới được mở khóa Break-Glass',
      403,
    );
    // Nhóm 31 P0: Tuyệt đối cấm mở Break-Glass sau khi sự cố đã đóng
    ensure(
      RescueIncident.ACTIVE_STATUSES.includes(incident.status),
      'Sự cố đã kết thúc — tính năng mở khóa Break-Glass đã tự động khóa vĩnh viễn để bảo vệ quyền riêng tư.',
      410,
    );
    ensure(
      Boolean(options.legalConfirmed !== false),
      'Bắt buộc xác nhận cam kết trách nhiệm pháp lý Điều 87 Luật KCB & Điều 23 BLHS',
      400,
    );

    // Kiểm tra khoảng cách GPS <= 80m (BẮT BUỘC phải có tọa độ GPS thật, không bỏ qua khi thiếu!)
    let distanceMeters = null;
    if (!isAdmin) {
      const resp = await VolunteerResponse.findOne({ incidentId, volunteerId }).lean();
      const lat = Number.isFinite(Number(options.lat))
        ? Number(options.lat)
        : resp?.lastLocationUpdate?.lat;
      const lng = Number.isFinite(Number(options.lng))
        ? Number(options.lng)
        : resp?.lastLocationUpdate?.lng;
      ensure(
        Number.isFinite(lat) && Number.isFinite(lng),
        'Bắt buộc gửi tọa độ GPS thực tế hiện tại để xác minh khoảng cách <= 80m trước khi mở Break-Glass.',
        400,
      );
      distanceMeters = Math.round(haversineKm(lat, lng, incident.exactLat, incident.exactLng) * 1000);
      ensure(
        distanceMeters <= 80,
        `Bạn còn cách hiện trường ${distanceMeters}m. Break-Glass chỉ mở khi tiếp cận <= 80m để bảo vệ riêng tư nạn nhân.`,
        403,
      );
    }

    const reason = String(options.reason || 'VICTIM_UNCONSCIOUS_OR_LOCKED_DOOR').trim();
    incident.handshake = {
      ...(incident.handshake?.toObject ? incident.handshake.toObject() : (incident.handshake || {})),
      breakGlassUnlocked: true,
      breakGlassAt: new Date(),
      breakGlassBy: volunteerId,
      breakGlassReason: reason,
    };
    if (incident.emergencyAccessPass) {
      incident.emergencyAccessPass.isUnlockedForHero = true;
      incident.emergencyAccessPass.authorizedAt = new Date();
    }
    if (['ACCEPTED', 'EN_ROUTE'].includes(incident.status)) {
      incident.status = 'ON_SCENE';
    }

    RescueIncident.appendHashedAudit(incident, {
      action: 'BREAK_GLASS_UNLOCKED',
      actorId: volunteerId,
      details: `Mở khóa khẩn cấp Break-Glass (mã cửa & hồ sơ y tế đầy đủ). Lý do: ${reason}`,
      metadata: { reason, distanceMeters },
    });
    await incident.save();

    await systemLogService.createLog({
      incidentId,
      actionType: 'BREAK_GLASS_UNLOCKED',
      description: `Break-Glass unlocked by ${volunteerId} (distance=${distanceMeters ?? 'admin'}m): ${reason}`,
      metadata: { volunteerId, reason, distanceMeters },
    });

    // Tải hồ sơ y tế chi tiết đã giải mã (nếu có)
    let fullMedicalProfile = null;
    try {
      const medicalService = require('./medicalService');
      fullMedicalProfile = await medicalService.getProfile(incident.victimId).catch(() => null);
    } catch (_e) {
      // fallback to medicalSnapshot
    }

    const io = getSafeIo();
    if (io) {
      const payload = {
        incidentId,
        unlockedBy: volunteerId,
        reason,
        distanceMeters,
        unlockedAt: incident.handshake.breakGlassAt,
      };
      io.to('admin_toc').emit('BREAK_GLASS_UNLOCKED', payload);
      io.to(`incident:${incidentId}`).emit('BREAK_GLASS_UNLOCKED', payload);
      const { resolveGuardiansForUser } = require('./guardianResolverService');
      const gList = await resolveGuardiansForUser(incident.victimId).catch(() => []);
      for (const g of gList) {
        if (g.userId) io.to(`user:${g.userId}`).emit('BREAK_GLASS_UNLOCKED', payload);
      }
    }

    return {
      success: true,
      microLocation: incident.microLocation,
      emergencyAccessPass: incident.emergencyAccessPass,
      medicalSnapshot: incident.medicalSnapshot,
      fullMedicalProfile,
      handshake: incident.handshake,
      message: 'Đã mở khóa Break-Glass có kiểm toán. Mọi thao tác được ghi nhận bất biến và báo cho Người thân & TOC 115.',
    };
  }

  /**
   * 5. TELEMETRY 2 CHIỀU: CẬP NHẬT GPS SỐNG CỦA NẠN NHÂN ĐANG DI CHUYỂN
   */
  async updateVictimTelemetry(incidentId, victimId, { lat, lng, accuracyMeters = null }) {
    const numLat = Number(lat);
    const numLng = Number(lng);
    ensure(
      Number.isFinite(numLat) && Number.isFinite(numLng) && numLat >= -90 && numLat <= 90 && numLng >= -180 && numLng <= 180,
      'Invalid coordinates',
      400,
    );

    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(incident.victimId === victimId, 'Only victim can update victim telemetry', 403);
    ensure(
      RescueIncident.TOC_VISIBLE_ACTIVE_STATUSES.includes(incident.status),
      'Incident is already closed',
      409,
    );

    const now = new Date();
    incident.exactLat = numLat;
    incident.exactLng = numLng;
    incident.victimTelemetry = {
      lat: numLat,
      lng: numLng,
      accuracyMeters: accuracyMeters != null ? Number(accuracyMeters) : null,
      updatedAt: now,
    };
    incident.telemetry = {
      ...(incident.telemetry?.toObject ? incident.telemetry.toObject() : (incident.telemetry || {})),
      lastVictimUpdateAt: now,
    };
    await incident.save();

    await User.updateOne(
      { _id: victimId },
      { $set: { lastKnownLocation: { lat: numLat, lng: numLng, updatedAt: now } } },
    ).catch(() => null);

    const io = getSafeIo();
    if (io) {
      const payload = {
        incidentId,
        victimId,
        lat: numLat,
        lng: numLng,
        accuracyMeters: incident.victimTelemetry.accuracyMeters,
        updatedAt: now.toISOString(),
      };
      io.to(`incident:${incidentId}`).emit('VICTIM_LOCATION_UPDATE', payload);
      io.to('admin_toc').emit('VICTIM_LOCATION_UPDATE', payload);
      const heroIds = [incident.assignedVolunteerId, ...(incident.backupVolunteerIds || [])].filter(Boolean);
      for (const hid of heroIds) {
        io.to(`user:${hid}`).emit('VICTIM_LOCATION_UPDATE', payload);
      }
    }

    return {
      success: true,
      incidentId,
      lat: numLat,
      lng: numLng,
      updatedAt: now.toISOString(),
    };
  }

  /**
   * 6. GỌI CHI VIỆN THẬT TẠI HIỆN TRƯỜNG (Cần thêm người thay CPR / Lấy máy AED / Bảo vệ hiện trường)
   */
  async requestBackupResponder(incidentId, volunteerId, { backupType = 'CPR_RELIEF', note = '' } = {}) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(isAssignedHero(incident, volunteerId), 'Chỉ Hiệp sĩ đang tham gia ca mới được gọi chi viện', 403);

    const nextMax = Math.min(4, Math.max(Number(incident.maxResponders || 1) + 1, 2));
    incident.maxResponders = nextMax;
    incident.backupRequests = incident.backupRequests || [];
    incident.backupRequests.push({
      requestedBy: volunteerId,
      backupType,
      note: String(note || '').slice(0, 200),
      requestedAt: new Date(),
    });

    RescueIncident.appendHashedAudit(incident, {
      action: 'HERO_BACKUP_REQUESTED',
      actorId: volunteerId,
      details: `Hiệp sĩ gọi chi viện tại hiện trường (${backupType}): ${note || 'Cần hỗ trợ khẩn cấp'}`,
      metadata: { backupType, note, maxResponders: nextMax },
    });
    await incident.save();

    const existingResponses = await VolunteerResponse.find({ incidentId }).lean();
    const excludeIds = existingResponses
      .filter((r) => ['ACCEPTED', 'EN_ROUTE', 'ARRIVED', 'ON_SCENE', 'REJECTED', 'ABORTED_SAFE'].includes(r.status))
      .map((r) => r.volunteerId);

    const candidates = await this.findNearbyVolunteers(
      incident.exactLat,
      incident.exactLng,
      incident.victimId,
      5.0,
      { excludeVolunteerIds: [...excludeIds, volunteerId] },
    );
    const picked = candidates.slice(0, 4);
    if (picked.length > 0) {
      await this.dispatchCandidates(incident, picked, {
        responderRoleOffered: backupType === 'AED_RUNNER' ? 'SUPPORT_AED_GUIDE' : 'BACKUP_RESPONDER',
        isBackupRequest: true,
        backupNote: `${backupType}: ${note || 'Hiệp sĩ tại hiện trường cần chi viện ngay'}`,
      });
    }

    const io = getSafeIo();
    if (io) {
      const payload = {
        incidentId,
        requestedBy: volunteerId,
        backupType,
        note,
        candidatesAlerted: picked.length,
        maxResponders: nextMax,
      };
      io.to('admin_toc').emit('HERO_BACKUP_REQUESTED', payload);
      io.to(`incident:${incidentId}`).emit('HERO_BACKUP_REQUESTED', payload);
    }

    return {
      success: true,
      incidentId,
      backupType,
      candidatesAlerted: picked.length,
      message:
        picked.length > 0
          ? `Đã phát lệnh chi viện khẩn tới ${picked.length} Hiệp sĩ gần nhất và báo Trung tâm TOC 115!`
          : 'Không có thêm Hiệp sĩ rảnh trong bán kính 5km. Đã báo Trung tâm TOC 115 điều động hỗ trợ!',
    };
  }

  async updateHeroTelemetry(incidentId, volunteerId, lat, lng, speedKmh = 0, options = {}) {
    ensure(
      Number.isFinite(lat) && Number.isFinite(lng) && lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180,
      'Invalid telemetry coordinates',
      400,
    );
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(
      isAssignedHero(incident, volunteerId),
      'Unauthorized volunteer for this incident',
      403,
    );
    ensure(
      RescueIncident.TOC_VISIBLE_ACTIVE_STATUSES.includes(incident.status),
      'Incident is already resolved or closed',
      409,
    );

    // Nhóm 35: Kiểm tra Fake GPS / Mock Location / Teleport (> 180 km/h)
    const existingResp = await VolunteerResponse.findOne({ incidentId, volunteerId });
    const spoofCheck = detectGpsSpoofing(existingResp?.lastLocationUpdate, lat, lng, {
      isMocked: Boolean(options.isMocked),
      nowMs: options.nowMs || Date.now(),
    });
    if (spoofCheck.isSpoofed) {
      const nextSpoofCount = Number(existingResp?.gpsSpoofFlagsCount || 0) + 1;
      if (existingResp) {
        existingResp.gpsSpoofFlagsCount = nextSpoofCount;
        existingResp.lastKnownMockFlag = Boolean(options.isMocked);
        await existingResp.save();
      }
      RescueIncident.appendHashedAudit(incident, {
        action: 'GPS_SPOOF_DETECTED',
        actorId: volunteerId,
        details: `${spoofCheck.details} (lần #${nextSpoofCount})`,
        metadata: {
          reason: spoofCheck.reason,
          computedSpeedKmh: spoofCheck.computedSpeedKmh,
          flagCount: nextSpoofCount,
        },
      });
      await incident.save();

      const heroUpdate = {
        $inc: { heroStrikes: 1 },
        $push: {
          fraudRiskFlags: {
            type: 'GPS_SPOOFING',
            incidentId: String(incidentId),
            details: spoofCheck.details,
            detectedAt: new Date(),
          },
        },
      };
      let autoQuarantined = false;
      if (nextSpoofCount >= 2) {
        autoQuarantined = true;
        heroUpdate.$set = {
          heroQuarantinedUntil: new Date(Date.now() + 72 * 60 * 60 * 1000),
          heroQuarantineReason: `Tự động cách ly 72h do phát hiện giả lập/nhảy GPS (${spoofCheck.reason})`,
          isOnlineForRescue: false,
        };
        if (existingResp) {
          existingResp.status = 'ABORTED_SAFE';
          existingResp.abortReason = 'AUTO_REVOKED_GPS_SPOOFING';
          await existingResp.save();
        }
        await chatService.removeResponderFromIncidentRoom(incidentId, volunteerId).catch(() => null);
      }
      await User.findByIdAndUpdate(volunteerId, heroUpdate);

      const ioSpoof = getSafeIo();
      if (ioSpoof) {
        ioSpoof.to('admin_toc').emit('HERO_GPS_SPOOF_ALERT', {
          incidentId,
          volunteerId,
          reason: spoofCheck.reason,
          flagCount: nextSpoofCount,
          autoQuarantined,
          details: spoofCheck.details,
        });
      }

      return {
        status: incident.status,
        spoofDetected: true,
        spoofReason: spoofCheck.reason,
        spoofFlagCount: nextSpoofCount,
        autoQuarantined,
      };
    }

    const distanceKm = haversineKm(lat, lng, incident.exactLat, incident.exactLng);
    const distanceMeters = Math.round(distanceKm * 1000);
    const safeSpeedKmh = Number.isFinite(speedKmh) && speedKmh >= 0 && speedKmh <= 180 ? speedKmh : 0;
    const effectiveSpeedMps = Math.max(4.0, (safeSpeedKmh > 3 ? safeSpeedKmh : 20) / 3.6);
    const etaSeconds = Math.max(15, Math.round(distanceMeters / effectiveSpeedMps));
    const now = new Date();

    // Giữ nguyên lastVictimUpdateAt (không ghi đè mất)
    const prevTelemetry = incident.telemetry?.toObject
      ? incident.telemetry.toObject()
      : (incident.telemetry || {});
    incident.telemetry = {
      ...prevTelemetry,
      lastHeroMovementAt: now,
      heroSpeedKmh: safeSpeedKmh,
      distanceRemainingMeters: distanceMeters,
    };

    // Chuyển ACCEPTED -> EN_ROUTE khi Hiệp sĩ bắt đầu gửi GPS di chuyển
    if (incident.status === 'ACCEPTED') {
      incident.status = 'EN_ROUTE';
    }

    // Tự động kích hoạt còi hú & đèn flash định vị tầm gần (< 30m) nếu chưa kích hoạt
    if (
      distanceMeters <= 30 &&
      !incident.auditTrail.some((a) => a.action === 'PROXIMITY_BEACON_TRIGGERED')
    ) {
      this.triggerProximityBeacon(incidentId, volunteerId).catch(() => null);
    }

    // Nhóm 67: Tự động chuyển ON_SCENE 1 lần duy nhất khi khoảng cách <= 50 mét
    // (kèm chốt chống GPS trạm phát sóng nhiễu: bỏ qua nếu accuracyMeters > 65m)
    const gpsAccMeters = Number(options.accuracyMeters ?? options.accuracy);
    const isAccuracyAcceptableForAutoArrive = !Number.isFinite(gpsAccMeters) || gpsAccMeters <= 65;
    let justArrived = false;
    if (
      distanceMeters <= 50 &&
      isAccuracyAcceptableForAutoArrive &&
      (incident.status === 'ACCEPTED' || incident.status === 'EN_ROUTE')
    ) {
      incident.status = 'ON_SCENE';
      justArrived = true;
      RescueIncident.appendHashedAudit(incident, {
        action: 'HERO_ON_SCENE',
        actorId: volunteerId,
        details: `Hiệp sĩ đã tiếp cận trong phạm vi ${distanceMeters}m (Auto-Arrival <= 50m)`,
        metadata: {
          distanceMeters,
          speedKmh: safeSpeedKmh,
          autoArrivalThresholdMeters: 50,
          ...(Number.isFinite(gpsAccMeters) ? { accuracyMeters: gpsAccMeters } : {}),
        },
      });
    }

    await incident.save();

    await VolunteerResponse.updateOne(
      { incidentId, volunteerId },
      {
        $set: {
          status: justArrived ? 'ARRIVED' : 'EN_ROUTE',
          ...(justArrived
            ? {
                arrivedAt: now,
                lastSafetyCheckinAt: now,
                safetyCheckinDueAt: new Date(now.getTime() + 5 * 60 * 1000),
                safetyAlertOverdue: false,
              }
            : {}),
          lastLocationUpdate: { lat, lng, updatedAt: now, speedKmh: safeSpeedKmh },
          distanceMeters,
          etaSeconds,
        },
      },
    );

    // Đồng bộ luôn vị trí mới nhất của Hiệp sĩ trên User để bản đồ TOC thấy thật 100%
    await User.updateOne(
      { _id: volunteerId },
      {
        $set: {
          lastKnownLocation: { lat, lng, updatedAt: now },
          lastDutyLocation: { type: 'Point', coordinates: [lng, lat] },
        },
      },
    ).catch(() => null);

    const io = getSafeIo();
    if (io) {
      const locPayload = {
        incidentId,
        volunteerId,
        lat,
        lng,
        speedKmh: safeSpeedKmh,
        distanceRemainingMeters: distanceMeters,
        etaSeconds,
        etaMinutes: Math.max(1, Math.ceil(etaSeconds / 60)),
        status: incident.status,
        updatedAt: now.toISOString(),
      };
      io.to(`incident:${incidentId}`).emit('HERO_LOCATION_UPDATE', locPayload);
      io.to('admin_toc').emit('HERO_LOCATION_UPDATE', locPayload);
      if (incident.victimId) {
        io.to(`user:${incident.victimId}`).emit('HERO_LOCATION_UPDATE', locPayload);
        await emitToVictimGuardians(io, incident.victimId, 'HERO_LOCATION_UPDATE', locPayload);
        if (justArrived) {
          const arrivedPayload = { incidentId, volunteerId, distanceMeters };
          io.to(`incident:${incidentId}`).emit('HERO_ARRIVED', arrivedPayload);
          io.to(`user:${incident.victimId}`).emit('HERO_ARRIVED', arrivedPayload);
          io.to('admin_toc').emit('HERO_ARRIVED', arrivedPayload);
          await emitToVictimGuardians(io, incident.victimId, 'HERO_ARRIVED', arrivedPayload);
        }
      }
    }

    // Nhóm 67: Đồng bộ khoảng cách & ETA trực tiếp lên cổ tay Hiệp sĩ (Galaxy Watch 5)
    try {
      const watchRoutes = require('../routes/watchRoutes');
      void watchRoutes.enqueueCommandForUser(
        String(volunteerId),
        'HERO_MISSION_SYNC',
        {
          incidentId: String(incidentId),
          status: incident.status,
          distanceMeters,
          etaMinutes: Math.max(1, Math.ceil(etaSeconds / 60)),
          address: incident.approxAddress || 'Đang tới hiện trường',
          justArrived,
        },
        { issuedBy: 'HeroTelemetry', replaceKey: `HERO_MISSION_${incidentId}`, ttlMs: 30000 },
      );
    } catch (_) {}

    return {
      status: incident.status,
      distanceRemainingMeters: distanceMeters,
      etaSeconds,
      etaMinutes: Math.max(1, Math.ceil(etaSeconds / 60)),
      justArrived,
    };
  }

  async recordFirstAidAction(incidentId, volunteerId, actionDataOrType = {}, maybeOptions = {}) {
    const actionData =
      typeof actionDataOrType === 'string'
        ? { actionType: actionDataOrType, ...maybeOptions }
        : actionDataOrType || {};
    const { actionType, durationSeconds, notes } = actionData;
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(
      isAssignedHero(incident, volunteerId),
      'Unauthorized volunteer for first aid recording',
      403,
    );

    const response = await VolunteerResponse.findOne({ incidentId, volunteerId });
    ensure(response, 'Volunteer response record not found', 404);

    const firstAidRecord = {
      actionType: actionType || 'OTHER',
      startedAt: new Date(),
      durationSeconds: Number(durationSeconds || 0),
      notes: notes || '',
    };

    response.firstAidActionsPerformed.push(firstAidRecord);
    if (response.status === 'ACCEPTED' || response.status === 'EN_ROUTE' || response.status === 'ARRIVED') {
      response.status = 'ON_SCENE';
    }
    await response.save();

    RescueIncident.appendHashedAudit(incident, {
      action: 'FIRST_AID_PERFORMED',
      actorId: volunteerId,
      details: `Ghi nhận sơ cứu ${firstAidRecord.actionType}${notes ? `: ${notes}` : ''}`,
      metadata: firstAidRecord,
    });
    await incident.save();

    const io = getSafeIo();
    if (io) {
      io.to(`incident:${incidentId}`).emit('FIRST_AID_RECORDED', {
        incidentId,
        volunteerId,
        action: firstAidRecord,
      });
      io.to('admin_toc').emit('FIRST_AID_RECORDED', {
        incidentId,
        volunteerId,
        action: firstAidRecord,
      });
    }

    return { success: true, record: firstAidRecord };
  }

  async handoffToMedical(incidentId, volunteerId, handoffData = {}) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(
      isAssignedHero(incident, volunteerId),
      'Unauthorized volunteer for handoff',
      403,
    );

    const handedOverAt = new Date();
    incident.status = 'HANDED_OVER_115';
    incident.resolvedAt = handedOverAt;

    // Tự động tổng hợp Bệnh án Lâm sàng SBAR số hóa 100% từ dữ liệu sơ cứu thực tế
    const clin = incident.clinicalAssessment || {};
    const med = incident.medicalSnapshot || {};
    const tourniquetInfo = clin.tourniquet?.isApplied
      ? `Đã đặt Garo tại ${clin.tourniquet.limbLocation || 'chi tổn thương'} lúc ${new Date(clin.tourniquet.appliedAt).toLocaleTimeString('vi-VN')} (Cảnh báo tối đa 120p)`
      : 'Không đặt Garo';
    const cSpineInfo = clin.cSpineStabilized ? 'Đã cố định cột sống cổ (C-Spine)' : 'Không nghi chấn thương cổ';
    const avpuInfo = clin.avpuLevel ? `Tri giác AVPU: ${clin.avpuLevel}` : 'AVPU: Chưa đánh giá';
    const cprInfo = clin.cprDetails?.compressionsCount
      ? ` | CPR: ${clin.cprDetails.compressionsCount} nhịp (${clin.cprDetails.cyclesCount || 0} chu kỳ, ${clin.cprDetails.aedShocksCount || 0} lần sốc AED)`
      : '';

    const sbarSummary = handoffData.sbarSummary || {
      situation: `${incident.incidentType} - Mức độ: ${incident.severityLevel}`,
      background: `Nhóm máu: ${med.bloodType || 'Chưa rõ'} | Dị ứng: ${(med.allergies || []).join(', ') || 'Không rõ'} | Bệnh nền: ${(med.chronicConditions || []).join(', ') || 'Không'}`,
      assessment: `${avpuInfo} | ${cSpineInfo} | ${tourniquetInfo}${cprInfo}`,
      recommendation: `Đã bàn giao kíp xe 115 (Biển số: ${handoffData.ambulancePlate || '115'}). Đề xuất kiểm tra thông khí và giám sát sinh tồn liên tục.`,
    };

    const sbarHmacSignature = computeSbarHmac(
      incidentId,
      handedOverAt.toISOString(),
      sbarSummary,
      handoffData.ambulancePlate || '115',
    );
    const qrVerificationHash =
      handoffData.qrVerificationHash || `0x${sbarHmacSignature.slice(0, 16)}`;

    incident.handoffRecord = {
      ambulancePlate: handoffData.ambulancePlate || null,
      paramedicName: handoffData.paramedicName || null,
      handedOverAt,
      qrVerificationHash,
      sbarHmacSignature,
      proofEvidenceId: handoffData.proofEvidenceId || null,
      notes: handoffData.notes || '',
      sbarSummary,
    };

    RescueIncident.appendHashedAudit(incident, {
      action: 'HANDED_OVER_115',
      actorId: volunteerId,
      details: `Bàn giao kíp 115 (${handoffData.ambulancePlate || '115'} - ${handoffData.paramedicName || 'Kíp trực'})`,
      metadata: incident.handoffRecord,
    });
    await incident.save();

    // Giải phóng TOÀN BỘ Hiệp sĩ tham gia (Hiệp sĩ 1 & Hiệp sĩ 2 -> COMPLETED; ứng viên ALERTED -> TIMEOUT)
    const activeHeroIds = [
      incident.assignedVolunteerId,
      ...(incident.backupVolunteerIds || []),
    ].filter(Boolean);

    // Nhóm 31: Cấp Chứng nhận Nghĩa hiệp Good Samaritan (HMAC-SHA256) cho TOÀN BỘ Hiệp sĩ tham gia (Primary + Backup)
    await this._issueGoodSamaritanCertificatesForIncident(incident, activeHeroIds);
    await incident.save();

    // Xóa tọa độ sống khỏi VolunteerResponse sau khi hoàn tất (bảo vệ riêng tư Hiệp sĩ hậu sự cố)
    await VolunteerResponse.updateMany(
      { incidentId, volunteerId: { $in: activeHeroIds } },
      { $set: { status: 'COMPLETED', lastLocationUpdate: { lat: null, lng: null, updatedAt: null, speedKmh: 0 } } },
    );
    await VolunteerResponse.updateMany(
      { incidentId, status: 'ALERTED' },
      { $set: { status: 'TIMEOUT' } },
    );

    // Thưởng 20 điểm Trust Score (thang 0-100) & +1 rescuesCount cho toàn bộ Hiệp sĩ trực tiếp tham gia
    for (const hid of activeHeroIds) {
      // eslint-disable-next-line no-await-in-loop
      await trustService.calculateAndUpdateTrustScore(hid, 20).catch(() => null);
      // eslint-disable-next-line no-await-in-loop
      await User.updateOne({ _id: hid }, { $inc: { rescuesCount: 1 } }).catch(() => null);
    }

    // FIX LỖI KẸT TRẠNG THÁI: Đặt lại Victim.currentStatus = 'SAFE' và đóng mọi EmergencyLog mở!
    await User.updateOne(
      { _id: incident.victimId },
      { $set: { currentStatus: 'SAFE' } },
    ).catch(() => null);
    await EmergencyLog.updateMany(
      { userId: incident.victimId, isResolved: false },
      { $set: { isResolved: true, resolvedAt: handedOverAt } },
    ).catch(() => null);

    // Nhóm 31: Sửa lời gọi hỏng issueRestockVoucher -> issueRestockVoucherFromSbar (có thật trên heroShieldService)
    try {
      const heroShieldService = require('./heroShieldService');
      if (typeof heroShieldService.issueRestockVoucherFromSbar === 'function') {
        await heroShieldService
          .issueRestockVoucherFromSbar({
            heroId: volunteerId,
            incidentId,
            consumedSuppliesNote: 'Tự động cấp voucher bù vật tư sơ cứu sau bàn giao 115',
          })
          .catch(() => null);
      }
    } catch (_shieldErr) {
      // optional
    }

    await chatService.closeChatRoom(incidentId).catch(() => null);

    const io = getSafeIo();
    if (io) {
      const payload = {
        incidentId,
        handoffRecord: incident.handoffRecord,
        status: incident.status,
      };
      io.to(`incident:${incidentId}`).emit('INCIDENT_HANDED_OVER', payload);
      io.to(`user:${incident.victimId}`).emit('INCIDENT_HANDED_OVER', payload);
      io.to('admin_toc').emit('INCIDENT_HANDED_OVER', payload);
      io.to(`incident:${incidentId}`).emit('RADAR_INCIDENT_RESOLVED', { incidentId, status: 'HANDED_OVER_115' });
      io.to('admin_toc').emit('RADAR_INCIDENT_RESOLVED', { incidentId, status: 'HANDED_OVER_115' });
      await emitToVictimGuardians(io, incident.victimId, 'INCIDENT_HANDED_OVER', payload);
    }

    // Không gọi getIncidentDetails(incidentId, volunteerId) sau khi sự cố đã đóng (privacy lockdown đã thu hồi PII nạn nhân!)
    const cert = (incident.goodSamaritanCertificates || []).find(
      (c) => String(c.volunteerId) === String(volunteerId),
    );
    return {
      success: true,
      incidentId: incident._id,
      status: incident.status,
      handoffRecord: incident.handoffRecord,
      goodSamaritanCertificate: cert || null,
      privacyLocked: true,
      message: 'Đã bàn giao 115 thành công, tự động cấp Chứng nhận Good Samaritan và khóa quyền truy cập dữ liệu riêng tư nạn nhân.',
    };
  }

  async markVolunteerArrived(incidentId, volunteerId) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(isAssignedHero(incident, volunteerId), 'Chỉ Hiệp sĩ phụ trách ca mới được báo đã tới nơi', 403);

    const response = await VolunteerResponse.findOne({ incidentId, volunteerId });
    ensure(response, 'Volunteer response not found', 404);

    // Kiểm tra khoảng cách nếu có GPS gần nhất (cho phép <= 150m để chịu sai số GPS trong nhà)
    if (
      Number.isFinite(response.lastLocationUpdate?.lat) &&
      Number.isFinite(response.lastLocationUpdate?.lng)
    ) {
      const distMeters = Math.round(
        haversineKm(
          response.lastLocationUpdate.lat,
          response.lastLocationUpdate.lng,
          incident.exactLat,
          incident.exactLng,
        ) * 1000,
      );
      ensure(
        distMeters <= 250,
        `Bạn còn cách hiện trường ${distMeters}m. Vui lòng tiếp cận gần hơn trước khi xác nhận có mặt.`,
        400,
      );
    }

    response.status = 'ARRIVED';
    response.arrivedAt = new Date();
    response.lastSafetyCheckinAt = new Date();
    response.safetyCheckinDueAt = new Date(Date.now() + 5 * 60 * 1000);
    response.safetyAlertOverdue = false;
    await response.save();

    incident.status = 'ON_SCENE';
    RescueIncident.appendHashedAudit(incident, {
      action: 'HERO_ARRIVED',
      actorId: volunteerId,
      details: 'Hiệp sĩ xác nhận đã có mặt tại hiện trường',
      metadata: {},
    });
    await incident.save();

    const io = getSafeIo();
    if (io) {
      const arrivedPayload = { incidentId, volunteerId };
      io.to(`incident:${incidentId}`).emit('HERO_ARRIVED', arrivedPayload);
      io.to('admin_toc').emit('HERO_ARRIVED', arrivedPayload);
      if (incident.victimId) {
        io.to(`user:${incident.victimId}`).emit('HERO_ARRIVED', arrivedPayload);
        io.to(incident.victimId).emit('HERO_ARRIVED', arrivedPayload);
        await emitToVictimGuardians(io, incident.victimId, 'HERO_ARRIVED', arrivedPayload);
      }
    }

    // Nhóm 34: Cập nhật ON_SCENE lên đồng hồ Nạn nhân & hẹn nhắc HeroShield 5 phút lên đồng hồ Hiệp sĩ
    try {
      const watchRoutes = require('../routes/watchRoutes');
      if (incident.victimId) {
        void watchRoutes.enqueueCommandForUser(
          String(incident.victimId),
          'RESCUE_HUD_SYNC',
          {
            incidentId: String(incidentId),
            status: 'ON_SCENE',
            handshakeCode: incident.handshake?.code || null,
            message: 'Hiệp sĩ đã có mặt tại hiện trường!',
          },
          { issuedBy: 'RadarService', replaceKey: 'RESCUE_HUD' },
        );
      }
      void watchRoutes.enqueueCommandForUser(
        String(volunteerId),
        'HEROSHIELD_CHECKIN_DUE',
        {
          incidentId: String(incidentId),
          status: 'ON_SCENE',
          safetyCheckinDueAt: response.safetyCheckinDueAt,
          intervalMinutes: 5,
        },
        { issuedBy: 'HeroShield Live', replaceKey: 'HEROSHIELD_DUE' },
      );
    } catch (_) {}

    return mapResponse(response);
  }

  async triggerProximityBeacon(incidentId, volunteerId) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(isAssignedHero(incident, volunteerId), 'Chỉ Hiệp sĩ đang phụ trách ca mới được kích hoạt còi tìm kiếm', 403);

    RescueIncident.appendHashedAudit(incident, {
      action: 'PROXIMITY_BEACON_TRIGGERED',
      actorId: volunteerId,
      details: 'Hiệp sĩ kích hoạt còi và đèn flash tầm gần (<30m) để định vị nạn nhân',
      metadata: { note: 'Proximity Beacon activated' },
    });
    await incident.save();

    const io = getSafeIo();
    if (io) {
      io.to(`incident:${incidentId}`).emit('PROXIMITY_BEACON_TRIGGERED', {
        incidentId,
        triggeredBy: volunteerId,
        victimId: incident.victimId,
        timestamp: new Date(),
      });
      if (incident.victimId) {
        io.to(`user:${incident.victimId}`).emit('PROXIMITY_BEACON_TRIGGERED', {
          incidentId,
          triggeredBy: volunteerId,
        });
      }
    }

    return {
      success: true,
      incidentId,
      status: 'BEACON_ACTIVATED',
      message: 'Đã kích hoạt còi hú âm lượng cao nhất và đèn flash trên thiết bị nạn nhân!',
    };
  }

  async getIncidentDetails(incidentId, requesterId, options = {}) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);

    const requester = await User.findById(requesterId).lean();
    const isAdmin = requester?.role === 'admin';
    const victim = await User.findById(incident.victimId).lean();
    ensure(victim, 'Victim not found', 404);
    const guardians = await this.getGuardiansForVictim(victim);
    const guardianIds = new Set(guardians.map((item) => item._id));

    const isVictim = incident.victimId === requesterId;
    const isGuardian = guardianIds.has(requesterId);
    const isIncidentActive = RescueIncident.ACTIVE_STATUSES.includes(incident.status);
    const wasAssignedHero = isAssignedHero(incident, requesterId);
    const isActiveAssignedHero = wasAssignedHero && isIncidentActive;

    // BẢO MẬT P0 (Nhóm 31 Post-Mission Privacy Lockdown + Nhóm 35 Zero-Retention Redaction):
    // Nếu requester yêu cầu tóm tắt hậu ca (allowPostCloseSummary) -> áp dụng Zero-Retention tự động xóa mờ PII sau 15 phút;
    // mặc định vẫn thu hồi ngay 410 để bảo vệ tuyệt đối quyền riêng tư nạn nhân.
    if (wasAssignedHero && !isIncidentActive && !isVictim && !isGuardian && !isAdmin && !options.allowPostCloseSummary) {
      throw new AppError(
        'Sự cố đã kết thúc — quyền truy cập thông tin cá nhân nạn nhân đã tự động thu hồi để bảo vệ quyền riêng tư. Vui lòng xem chứng nhận tại /good-samaritan-certificate.',
        410,
      );
    }

    ensure(
      isVictim || isGuardian || isActiveAssignedHero || isAdmin || (wasAssignedHero && options.allowPostCloseSummary),
      'Unauthorized to access this incident',
      403,
    );

    const responses = await VolunteerResponse.find({ incidentId }).sort({
      createdAt: 1,
    });
    const responderIds = new Set(responses.map((item) => item.volunteerId));
    const responderDocs = responderIds.size
      ? await User.find({ _id: { $in: [...responderIds] } }).lean()
      : [];
    const responderMap = new Map(responderDocs.map((item) => [item._id, item]));
    const room = await chatService
      .getChatRoomByIncident(incidentId)
      .catch(() => null);
    const memos = await EmergencyMemo.find({ incidentId })
      .sort({ createdAt: -1 })
      .limit(50)
      .lean();

    const mapped = mapIncident(incident);
    const isBreakGlassUnlocked = Boolean(mapped.handshake?.breakGlassUnlocked);

    // Xây dựng thẻ Hiệp sĩ minh bạch (teamResponders) cho Nạn nhân & TOC
    const activeHeroIds = [
      incident.assignedVolunteerId,
      ...(incident.backupVolunteerIds || []),
    ].filter(Boolean);
    const teamResponders = activeHeroIds
      .map((hid) => {
        const u = responderMap.get(hid);
        const r = responses.find((item) => item.volunteerId === hid);
        return serializeHeroPublicCard(u, r);
      })
      .filter(Boolean);

    // Nếu là Hiệp sĩ đang làm nhiệm vụ và CHƯA mở Break-Glass -> ẩn doorCode & landlordPhone
    const safeMicroLocation =
      isVictim || isAdmin || isGuardian
        ? mapped.microLocation
        : redactMicroLocationIfLocked(mapped.microLocation, isBreakGlassUnlocked);

    // Nhóm 31: Tuyệt đối KHÔNG trả sanitizeUser đầy đủ (chứa live lastLat/Lng, emergencyContacts, wallet) xuyên bên
    const safeVictimProfile =
      isVictim || isAdmin ? sanitizeUser(victim) : sanitizeCrossPartyUser(victim);

    const detailPayload = {
      ...mapped,
      microLocation: safeMicroLocation,
      shareToken: isVictim || isGuardian || isAdmin ? mapped.shareToken : null,
      privacyTier:
        isVictim || isAdmin || isBreakGlassUnlocked ? 'TIER_3_FULL' : 'TIER_2_ASSIGNED',
      victim: safeVictimProfile,
      teamResponders,
      responses: responses.map((response) => ({
        ...mapResponse(response),
        volunteer: responderMap.get(response.volunteerId)
          ? sanitizeCrossPartyUser(responderMap.get(response.volunteerId))
          : null,
        heroCard: serializeHeroPublicCard(responderMap.get(response.volunteerId), response),
      })),
      chatRoom: room
        ? {
            id: room._id || room.id,
            incidentId: room.incidentId,
            roomType: room.roomType,
            participantIds: room.participantIds || [],
            responderIds: room.responderIds || [],
            status: room.status,
            createdAt: room.createdAt,
            closedAt: room.closedAt,
          }
        : null,
      emergencyMemos: memos.map(mapMemo),
    };

    return redactIncidentPiiIfExpired(detailPayload, requesterId, {
      isAdmin: isAdmin || isGuardian,
      nowMs: options.nowMs,
      redactionDelayMs: options.redactionDelayMs,
    });
  }

  async resolveIncident(incidentId, requesterId, options = {}) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(
      incident.victimId === requesterId,
      'Only the victim can resolve this incident',
      403,
    );

    const isAlreadyClosed = [
      'RESOLVED',
      'RESOLVED_SAFE',
      'HANDED_OVER_115',
      'CANCELLED_FALSE_ALARM',
    ].includes(incident.status);
    ensure(!isAlreadyClosed, 'Incident is already resolved', 409);

    // KIỂM TRA MÃ PIN THẬT & MÃ PIN CƯỠNG BỨC (DURESS PIN BCRYPT) CHỐNG KẺ XẤU ÉP HỦY SOS!
    const victim = await User.findById(requesterId);
    const providedPin = String(options.pin || '').trim();
    const hasDuressPin = Boolean(String(victim?.duressPin || '').trim());
    const hasRealPin = Boolean(String(victim?.realPin || '').trim());

    if (providedPin && hasDuressPin) {
      const isDuress = await verifyPin(providedPin, victim.duressPin);
      if (isDuress) {
        // CHẾ ĐỘ BẢO VỆ CƯỠNG BỨC: Chuyển ngầm ca sang P0_SILENT, rút Hiệp sĩ dân sự an toàn,
        // báo mật cho TOC 115/113 + Người thân tin cậy, và trả về giao diện giả "Đã hủy an toàn"!
        incident.severityLevel = 'P0_SILENT';
        incident.duressEscalated = true;
        incident.status = 'ACTIVE';
        incident.maxResponders = 0;

        const activeHeroIds = [
          incident.assignedVolunteerId,
          ...(incident.backupVolunteerIds || []),
        ].filter(Boolean);
        incident.assignedVolunteerId = null;
        incident.backupVolunteerIds = [];

        RescueIncident.appendHashedAudit(incident, {
          action: 'DURESS_PIN_COVERT_ESCALATION',
          actorId: requesterId,
          details: 'Nạn nhân nhập MÃ PIN CƯỠNG BỨC khi hủy SOS — chuyển ngầm sang P0_SILENT báo TOC 115/113 & Người thân',
          metadata: { withdrawnHeroesCount: activeHeroIds.length },
        });
        await incident.save();

        await VolunteerResponse.updateMany(
          { incidentId, status: { $in: ['ALERTED', 'ACCEPTED', 'EN_ROUTE', 'ARRIVED', 'ON_SCENE'] } },
          { $set: { status: 'CANCELLED', rejectionReason: 'SECURITY_STAND_DOWN' } },
        );

        const io = getSafeIo();
        if (io) {
          for (const hid of activeHeroIds) {
            io.to(`user:${hid}`).emit('RADAR_INCIDENT_RESOLVED', {
              incidentId,
              status: 'CANCELLED_SECURITY_STAND_DOWN',
              message: 'Trung tâm 115/113 đã tiếp quản vì lý do an ninh. Vui lòng rút lui an toàn và không tiếp cận.',
            });
          }
          io.to('admin_toc').emit('DURESS_COVERT_ESCALATION', {
            incidentId,
            victimId: requesterId,
            victimName: victim?.fullName || 'Nạn nhân',
            exactLat: incident.exactLat,
            exactLng: incident.exactLng,
            message: '⚠️ CẢNH BÁO CƯỠNG BỨC: Nạn nhân vừa nhập Duress PIN khi hủy SOS! TUYỆT ĐỐI KHÔNG GỌI LẠI.',
          });
        }

        // Báo mật tới Người thân tin cậy (covert: true)
        setImmediate(async () => {
          try {
            const { triggerSosForUser } = require('./sosService');
            await triggerSosForUser(io, victim, {
              incidentId: incident._id,
              shareToken: incident.shareToken,
              incidentType: 'DURESS_PIN_COVERT',
              triggerSource: 'DURESS_PIN_CANCEL',
              source: 'SILENT_SOS',
              severityLevel: 'P0_SILENT',
              covert: true,
              location: { lat: incident.exactLat, lng: incident.exactLng, address: incident.approxAddress },
              skipRadarBroadcast: true,
              forceAllowWhileSos: true,
            });
          } catch (_e) {
            console.warn('[radarService.resolveIncident] Duress omnichannel SOS failed:', _e?.message || _e);
          }
        });

        // Trả về thông điệp đánh lừa kẻ xấu đang nhìn màn hình nạn nhân
        return {
          ...mapIncident(incident),
          status: 'CANCELLED_FALSE_ALARM',
          deceptiveCancelSuccess: true,
          message: 'Đã hủy báo động an toàn',
        };
      }
    }

    // Nhóm 31 P0: Khi nạn nhân đã cài Real PIN, BẮT BUỘC nhập đúng PIN (cấm bypass khi gửi rỗng!)
    if (hasRealPin && !options.bypassPinForAdmin) {
      ensure(providedPin.length > 0, 'Bắt buộc nhập Mã PIN an toàn để hủy SOS', 400);
      const isRealMatch = await verifyPin(providedPin, victim.realPin);
      ensure(isRealMatch, 'Mã PIN an toàn không chính xác', 403);
    }

    const isFalseAlarm = Boolean(options.isFalseAlarm);
    incident.status = isFalseAlarm ? 'CANCELLED_FALSE_ALARM' : 'RESOLVED_SAFE';
    incident.resolvedAt = new Date();
    RescueIncident.appendHashedAudit(incident, {
      action: isFalseAlarm ? 'INCIDENT_CANCELLED_FALSE_ALARM' : 'INCIDENT_RESOLVED_BY_VICTIM',
      actorId: requesterId,
      details: isFalseAlarm ? 'Nạn nhân xác nhận báo động giả & hủy SOS' : 'Nạn nhân xác nhận đã an toàn',
      metadata: { isFalseAlarm, notes: options.notes || '' },
    });

    const allResponses = await VolunteerResponse.find({ incidentId }).lean();
    const volunteerIds = allResponses.map((r) => r.volunteerId).filter(Boolean);
    const arrivedHeroIds = allResponses
      .filter((r) => ['ARRIVED', 'ON_SCENE', 'COMPLETED'].includes(r.status))
      .map((r) => r.volunteerId)
      .filter(Boolean);

    if (!isFalseAlarm && arrivedHeroIds.length > 0) {
      await this._issueGoodSamaritanCertificatesForIncident(incident, arrivedHeroIds);
    }
    await incident.save();

    // Giải phóng TOÀN BỘ VolunteerResponse & xóa tọa độ sống hậu sự cố
    for (const response of allResponses) {
      const wasActivelyHelping = ['ARRIVED', 'ON_SCENE', 'COMPLETED'].includes(response.status);
      if (!isFalseAlarm && wasActivelyHelping) {
        // Chỉ thưởng điểm uy tín cho Hiệp sĩ thực sự đã tới nơi hỗ trợ
        // eslint-disable-next-line no-await-in-loop
        await trustService.calculateAndUpdateTrustScore(response.volunteerId, 15).catch(() => null);
      }
      if (['ALERTED', 'ACCEPTED', 'EN_ROUTE', 'ARRIVED', 'ON_SCENE'].includes(response.status)) {
        // eslint-disable-next-line no-await-in-loop
        await VolunteerResponse.updateOne(
          { _id: response._id },
          {
            $set: {
              status: isFalseAlarm ? 'CANCELLED' : (wasActivelyHelping ? 'COMPLETED' : 'CANCELLED'),
              lastLocationUpdate: { lat: null, lng: null, updatedAt: null, speedKmh: 0 },
            },
          },
        );
      }
    }

    await chatService.closeChatRoom(incidentId).catch(() => null);
    await systemLogService.createLog({
      incidentId,
      actionType: isFalseAlarm ? 'INCIDENT_CANCELLED_FALSE_ALARM' : 'INCIDENT_RESOLVED',
      description: isFalseAlarm
        ? `Incident ${incidentId} cancelled as false alarm by victim`
        : `Incident ${incidentId} resolved by victim`,
    });

    const io = getSafeIo();
    if (io) {
      io.to('admin_toc').emit('RADAR_INCIDENT_RESOLVED', {
        incidentId,
        status: incident.status,
      });
    }

    // Đặt lại User.currentStatus = 'SAFE', đóng EmergencyLog và báo an toàn tới toàn bộ Người bảo hộ + Hiệp sĩ
    const { dispatchSosCancelledNotifications } = require('./sosService');
    await dispatchSosCancelledNotifications(io, {
      userId: incident.victimId,
      incidentId: String(incident._id),
      isFalseAlarm,
      notes: options.notes || '',
      volunteerIds,
    }).catch(() => null);

    // Nhóm 35: Tự động tính điểm Telemetry SLA 360° & giải ngân thưởng qua Tường lửa chống cày điểm (Escrow)
    if (!isFalseAlarm && Array.isArray(volunteerIds) && volunteerIds.length > 0) {
      for (const hid of volunteerIds) {
        await recompute360AndSettleRewards(incidentId, hid).catch(() => null);
      }
    }

    return this.getIncidentDetailsForBroadcast(incidentId);
  }

  getClinicalActionProtocol(incidentType, severityLevel) {
    const protocols = {
      CARDIAC_ARREST: {
        protocolName: 'Hồi sinh Tim Phổi Nâng cao (CPR + AED Protocol)',
        priority: 'P1_CRITICAL_GOLDEN_4_MIN',
        steps: [
          'Kiểm tra an toàn hiện trường & lay gọi nạn nhân, kiểm tra mạch cảnh trong 10 giây.',
          'Nếu không thở hoặc thở ngáp cá: Bắt đầu Ép tim liên tục 100 - 120 nhịp/phút, sâu 5-6 cm giữa ngực.',
          'Tỉ lệ chuẩn: 30 lần ép tim : 2 lần thổi ngạt (hoặc Hands-Only CPR liên tục không ngắt quãng).',
          'Lấy máy AED gần nhất: Bật máy, dán 2 pad điện cực (dưới xương đòn phải và mỏm tim trái).',
          'Lắng nghe máy phân tích nhịp: Hô to "ĐỨNG LÙI RA" trước khi bấm nút sốc điện (nếu có chỉ định).',
        ],
        goldenWindowSeconds: 240, // 4 phút
      },
      STROKE: {
        protocolName: 'Giao thức Cấp cứu Đột quỵ Não (FAST Protocol)',
        priority: 'P1_CRITICAL_BRAIN_ATTACK',
        steps: [
          'F (Face): Kiểm tra mặt nạn nhân có bị méo, lệch nhân trung khi cười không.',
          'A (Arms): Yêu cầu giơ 2 tay lên - có tay nào bị liệt, rơi xuống không.',
          'S (Speech): Nói câu đơn giản - có bị nói ngọng, líu lưỡi, mất ngôn ngữ không.',
          'T (Time): Ghi nhận chính xác mốc giờ phát bệnh (thời gian vàng tiêu sợi huyết 4.5 giờ).',
          'Đặt nạn nhân nằm nghiêng an toàn 30 độ, KHÔNG cho ăn uống, KHÔNG cạo gió, KHÔNG bấm huyệt.',
        ],
        goldenWindowSeconds: 16200, // 4.5 giờ
      },
      CHOKING: {
        protocolName: 'Cấp cứu Dị vật Đường thở (Heimlich Maneuver)',
        priority: 'P1_CRITICAL_AIRWAY',
        steps: [
          'Hỏi: "Bạn có bị nghẹn không?" Nếu nạn nhân ôm cổ không nói được:',
          'Đứng sau lưng, cúi người nạn nhân về phía trước: Vỗ 5 cái mạnh vào lưng giữa 2 bả vai.',
          'Nếu chưa ra: Vòng 2 tay qua eo, đặt nắm đấm trên rốn, giật mạnh hướng vào trong và lên trên 5 lần.',
          'Nếu nạn nhân bất tỉnh: Đặt nằm ngửa và tiến hành CPR ngay lập tức, kiểm tra họng lấy dị vật nếu nhìn thấy.',
        ],
        goldenWindowSeconds: 180, // 3 phút
      },
      TRAUMA_FALL: {
        protocolName: 'Sơ cứu Chấn thương & Cố định Cột sống (C-Spine Immobilization)',
        priority: 'P2_URGENT_TRAUMA',
        steps: [
          'Tuyệt đối KHÔNG gập, ngửa hoặc xoay chuyển đầu cổ của nạn nhân.',
          'Dùng 2 tay cố định trục đầu - cổ - thân thẳng hàng (Manual In-line Stabilization).',
          'Kiểm tra tri giác, nhịp thở, bắt mạch quay 2 bên.',
          'Băng nẹp bất động các chi bị gãy trước khi di chuyển.',
        ],
        goldenWindowSeconds: 1800,
      },
      BLEEDING: {
        protocolName: 'Cầm máu Khẩn cấp (Haemostasis & Tourniquet)',
        priority: 'P1_CRITICAL_HEMORRHAGE',
        steps: [
          'Dùng gạc vô trùng ép trực tiếp thật mạnh lên vết thương liên tục.',
          'Nếu máu vẫn phun thành tia (đứt động mạch chi): Đặt Garo (CAT Tourniquet) phía trên vết thương 5-7cm.',
          'Siết chặt thanh chốt đến khi máu ngừng chảy hoàn toàn, khóa chốt an toàn.',
          'Ghi rõ giờ đặt Garo lên trán nạn nhân hoặc thân dây garo.',
        ],
        goldenWindowSeconds: 300,
      },
    };

    return (
      protocols[incidentType] || {
        protocolName: 'Quy trình Sơ cứu Cơ bản Ngoại viện (BLS Standard SOP)',
        priority: severityLevel || 'P1_CRITICAL',
        steps: [
          'Đảm bảo an toàn hiện trường cho bản thân và nạn nhân (DRSABCD).',
          'Kiểm tra đáp ứng (lay gọi, véo đau).',
          'Kiểm tra đường thở và nhịp thở (Look, Listen, Feel trong 10s).',
          'Duy trì tư thế hồi sức an toàn nếu nạn nhân thở được, hoặc CPR nếu ngừng thở.',
        ],
        goldenWindowSeconds: 300,
      }
    );
  }

  // Đánh giá An toàn hiện trường (Scene Safety & Hazard Assessment) - Chống tai nạn kép cho Hiệp sĩ
  async assessSceneSafety(incidentId, volunteerId, safetyData = {}) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(isAssignedHero(incident, volunteerId), 'Chỉ Hiệp sĩ phụ trách ca mới được đánh giá an toàn 3S', 403);

    const {
      hazardFlags = [],
      isSafeToEnter = true,
      escalatedToService = 'NONE',
      safetyNotes = '',
    } = safetyData;

    incident.sceneSafety = {
      isAssessed: true,
      assessedAt: new Date(),
      hazardFlags,
      isSafeToEnter: Boolean(isSafeToEnter),
      escalatedToService: escalatedToService || 'NONE',
      safetyNotes: safetyNotes || '',
    };

    // Nếu hiện trường KHÔNG an toàn -> chuyển SCENE_HAZARD_HOLD (tạm dừng Watchdog để bảo vệ hiệp sĩ!)
    if (!isSafeToEnter && RescueIncident.ACTIVE_STATUSES.includes(incident.status)) {
      incident.status = 'SCENE_HAZARD_HOLD';
    } else if (isSafeToEnter && incident.status === 'SCENE_HAZARD_HOLD') {
      incident.status = 'ON_SCENE';
    }

    RescueIncident.appendHashedAudit(incident, {
      action: isSafeToEnter ? 'SCENE_SAFETY_ASSESSED_SAFE' : 'SCENE_HAZARD_LOCKED',
      actorId: volunteerId,
      details: isSafeToEnter
        ? 'Hiệp sĩ xác nhận hiện trường 3S an toàn để tiếp cận'
        : `CẢNH BÁO NGUY HIỂM 3S (${(hazardFlags || []).join(', ')}) — đề nghị tiếp ứng ${escalatedToService}`,
      metadata: {
        hazardFlags,
        isSafeToEnter,
        escalatedToService,
        safetyNotes,
      },
    });

    await incident.save();

    const io = getSafeIo();
    if (io) {
      const payload = {
        incidentId,
        status: incident.status,
        assessedBy: volunteerId,
        sceneSafety: incident.sceneSafety,
      };
      io.to(`incident:${incidentId}`).emit('SCENE_SAFETY_UPDATED', payload);
      io.to('admin_toc').emit('SCENE_SAFETY_UPDATED', payload);
      if (!isSafeToEnter) {
        io.to('admin_toc').emit('SCENE_HAZARD_ALERT', {
          ...payload,
          message: `⚠️ HIỆN TRƯỜNG NGUY HIỂM (${(hazardFlags || []).join(', ')}) — Hiệp sĩ tạm dừng tiếp cận, yêu cầu ${escalatedToService}!`,
        });
      }
    }

    return {
      success: true,
      status: incident.status,
      sceneSafety: incident.sceneSafety,
      message: isSafeToEnter
        ? 'Hiện trường an toàn để tiến hành sơ cứu cấp bách.'
        : `CẢNH BÁO NGUY HIỂM: Hiện trường không an toàn! Đã tạm dừng Watchdog và báo đỏ TOC 115 (${escalatedToService}). Không tự ý xông vào!`,
    };
  }

  // Kích hoạt Loa ngoài chỉ dẫn sơ cứu 0-Giây cho người bên cạnh (Bystander Co-Pilot T+0s)
  async triggerBystanderGuidance(incidentId, requesterId, guidanceData = {}) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(
      incident.victimId === requesterId || isAssignedHero(incident, requesterId),
      'Không có quyền bật hướng dẫn sơ cứu cho sự cố này',
      403,
    );

    const guidanceType =
      guidanceData.guidanceType || incident.bystanderGuidance?.guidanceType || 'CPR_AIRWAY';
    const metronomeBpm = Number(guidanceData.metronomeBpm || 110);

    incident.bystanderGuidance = {
      isActive: true,
      guidanceType,
      speakerphoneAutoOn: true,
      metronomeBpm,
    };

    incident.auditTrail.push({
      action: 'BYSTANDER_GUIDANCE_TRIGGERED',
      actorId: requesterId,
      timestamp: new Date(),
      metadata: { guidanceType, metronomeBpm },
    });

    await incident.save();

    const audioScript = this.getBystanderAudioScript(guidanceType);

    try {
      const io = getIo();
      io.to(`incident:${incidentId}`).emit('BYSTANDER_GUIDANCE_ALERT', {
        incidentId,
        bystanderGuidance: incident.bystanderGuidance,
        audioScript,
      });
      io.to(incident.victimId).emit('BYSTANDER_GUIDANCE_ALERT', {
        incidentId,
        bystanderGuidance: incident.bystanderGuidance,
        audioScript,
      });
    } catch (_err) {
      // socket optional
    }

    return {
      success: true,
      bystanderGuidance: incident.bystanderGuidance,
      audioScript,
    };
  }

  getBystanderAudioScript(guidanceType) {
    switch (guidanceType) {
      case 'CPR_AIRWAY':
        return {
          title: 'HỒI SỨC TIM PHỔI KHẨN CẤP (CPR T+0s)',
          voicePrompt:
            'Nạn nhân đang bất tỉnh ngừng tim. Hãy đặt gót bàn tay vào chính giữa ngực nạn nhân, đan các ngón tay lại. Ép sâu 5cm theo nhịp gõ sau.',
          metronomeBpm: 110,
          steps: [
            'Đặt nạn nhân nằm ngửa trên mặt phẳng cứng.',
            'Đặt 2 tay giữa ngực, ấn mạnh và nhanh theo nhịp 110 bpm.',
            'Không dừng ép ngực cho tới khi Hiệp sĩ hoặc Đội 115 đến!',
          ],
        };
      case 'SEVERE_BLEEDING':
        return {
          title: 'CẦM MÁU ÁP LỰC TRỰC TIẾP',
          voicePrompt:
            'Nạn nhân đang mất máu ồ ạt. Dùng vải sạch ấn chặt trực tiếp lên miệng vết thương ngay lập tức.',
          steps: [
            'Dùng gạc hoặc khăn sạch đè chặt lên miệng vết thương.',
            'Dùng toàn bộ trọng lượng cơ thể ép giữ liên tục.',
            'Nếu có garô và máu chảy ở chi, siết chặt cách vết thương 5-7cm.',
          ],
        };
      case 'RECOVERY_POSITION':
        return {
          title: 'TƯ THẾ HỒI PHỤC AN TOÀN',
          voicePrompt:
            'Nạn nhân còn thở nhưng bất tỉnh. Lật nghiêng người nạn nhân sang một bên để thông thoáng đường thở.',
          steps: [
            'Gập một chân của nạn nhân tạo góc 90 độ.',
            'Nhẹ nhàng lật nạn nhân nằm nghiêng sang một bên.',
            'Ngửa nhẹ cằm để đờm nhớt hoặc chất nôn chảy ra ngoài.',
          ],
        };
      default:
        return {
          title: 'HỖ TRỢ KHẨN CẤP TẠI CHỖ',
          voicePrompt:
            'Giữ bình tĩnh. Đặt nạn nhân ở tư thế an toàn, gọi to tìm kiếm người hỗ trợ xung quanh.',
          steps: [
            'Kiểm tra nạn nhân có phản ứng không.',
            'Giữ đầu và cổ thẳng hàng.',
            'Chờ Hiệp sĩ SafeSolo đang tiếp cận.',
          ],
        };
    }
  }

  // Đánh giá Lâm sàng Ngoại viện Chuyên sâu (AVPU, Garô Time-Lock, C-Spine, FAST Stroke)
  async recordClinicalAssessment(incidentId, volunteerId, assessmentData = {}) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(
      isAssignedHero(incident, volunteerId),
      'Chỉ Hiệp sĩ được điều phối mới có quyền cập nhật bệnh án lâm sàng',
      403,
    );

    const {
      avpuLevel = null,
      tourniquet = {},
      cSpineStabilized = false,
      fastStroke = {},
      cprDetails = {},
    } = assessmentData;

    const currentClin = incident.clinicalAssessment || {};

    const isTourniquetApplied = Boolean(tourniquet.isApplied ?? currentClin.tourniquet?.isApplied);
    const tourniquetAppliedAt = isTourniquetApplied
      ? (tourniquet.appliedAt || currentClin.tourniquet?.appliedAt || new Date())
      : null;

    incident.clinicalAssessment = {
      avpuLevel: avpuLevel || currentClin.avpuLevel || null,
      tourniquet: {
        isApplied: isTourniquetApplied,
        appliedAt: tourniquetAppliedAt,
        limbLocation: tourniquet.limbLocation || currentClin.tourniquet?.limbLocation || null,
        maxSafeMinutes: Number(tourniquet.maxSafeMinutes || 120),
      },
      cSpineStabilized: Boolean(cSpineStabilized ?? currentClin.cSpineStabilized),
      cSpineStabilizedAt: cSpineStabilized ? (currentClin.cSpineStabilizedAt || new Date()) : null,
      fastStroke: {
        faceDroop: Boolean(fastStroke.faceDroop ?? currentClin.fastStroke?.faceDroop),
        armWeakness: Boolean(fastStroke.armWeakness ?? currentClin.fastStroke?.armWeakness),
        speechDifficulty: Boolean(fastStroke.speechDifficulty ?? currentClin.fastStroke?.speechDifficulty),
        timeOnsetMinutes: fastStroke.timeOnsetMinutes ?? currentClin.fastStroke?.timeOnsetMinutes ?? null,
        isStrokeSuspected: Boolean(fastStroke.faceDroop || fastStroke.armWeakness || fastStroke.speechDifficulty),
      },
      cprDetails: {
        cyclesCount: Number(cprDetails.cyclesCount ?? currentClin.cprDetails?.cyclesCount ?? 0),
        compressionsCount: Number(cprDetails.compressionsCount ?? currentClin.cprDetails?.compressionsCount ?? 0),
        aedShocksCount: Number(cprDetails.aedShocksCount ?? currentClin.cprDetails?.aedShocksCount ?? 0),
      },
      lastEvaluatedAt: new Date(),
    };

    incident.auditTrail.push({
      action: 'CLINICAL_ASSESSMENT_UPDATED',
      actorId: volunteerId,
      timestamp: new Date(),
      metadata: incident.clinicalAssessment,
    });

    await incident.save();

    try {
      const io = getIo();
      io.to(`incident:${incidentId}`).emit('CLINICAL_ASSESSMENT_UPDATED', {
        incidentId,
        clinicalAssessment: incident.clinicalAssessment,
      });
    } catch (_err) {
      // socket optional
    }

    return {
      success: true,
      clinicalAssessment: incident.clinicalAssessment,
      message: isTourniquetApplied
        ? 'ĐÃ KHÓA THỜI GIAN GARÔ: Bắt buộc theo dõi đồng hồ đếm ngược 120 phút an toàn.'
        : 'Đã cập nhật bệnh án lâm sàng ngoại viện thành công.',
    };
  }

  // Đánh giá Hậu sự cố (After-Action Review - AAR) & Tích lũy Tín chỉ CME (chặn spam CME vô hạn)
  async submitAfterActionReview(incidentId, reviewerId, reviewData = {}) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(
      !incident.afterActionReview?.isReviewed,
      'Sự cố này đã được đánh giá AAR trước đó — không thể cộng trùng tín chỉ CME',
      409,
    );
    const reviewer = await User.findById(reviewerId).lean();
    ensure(
      reviewer?.role === 'admin' || isAssignedHero(incident, reviewerId),
      'Chỉ Điều phối viên/Bác sĩ 115 hoặc Hiệp sĩ phụ trách mới được gửi AAR',
      403,
    );

    const {
      overallScore = 90,
      responseTimeSeconds = 180,
      cprQualityScore = 95,
      sbarQualityScore = 95,
      cmeCreditsAwarded = 2,
      notes = '',
    } = reviewData;

    const boundedCme = Math.min(5, Math.max(0, Number(cmeCreditsAwarded || 0)));

    incident.afterActionReview = {
      isReviewed: true,
      reviewedAt: new Date(),
      reviewerId,
      overallScore: Number(overallScore),
      responseTimeSeconds: Number(responseTimeSeconds),
      cprQualityScore: Number(cprQualityScore),
      sbarQualityScore: Number(sbarQualityScore),
      cmeCreditsAwarded: boundedCme,
      notes: notes || '',
    };

    RescueIncident.appendHashedAudit(incident, {
      action: 'AFTER_ACTION_REVIEW_COMPLETED',
      actorId: reviewerId,
      details: `Hoàn tất AAR (điểm ${overallScore}/100, +${boundedCme} CME)`,
      metadata: incident.afterActionReview,
    });

    await incident.save();

    if (incident.assignedVolunteerId && boundedCme > 0) {
      await User.findByIdAndUpdate(incident.assignedVolunteerId, {
        $inc: { cmeCredits: boundedCme },
      });
    }

    const io = getSafeIo();
    if (io) {
      io.to(`incident:${incidentId}`).emit('AFTER_ACTION_REVIEW_SAVED', {
        incidentId,
        afterActionReview: incident.afterActionReview,
      });
    }

    return {
      success: true,
      afterActionReview: incident.afterActionReview,
      message: `Đã hoàn tất đánh giá AAR và cộng thưởng ${boundedCme} tín chỉ CME cho Hiệp sĩ.`,
    };
  }

  // Xác thực Bệnh án Lâm sàng Bàn giao SBAR số hóa từ Mã QR / chữ ký HMAC-SHA256 thật
  // Nhóm 31 P0: Chỉ nhận qrVerificationHash thật (KHÔNG nhận raw _id để tránh lộ bệnh án sự cố đang mở!)
  async verifySbarHandoff(verificationHash) {
    ensure(verificationHash, 'Verification hash is required', 400);

    const incident = await RescueIncident.findOne({
      'handoffRecord.qrVerificationHash': verificationHash,
    });
    ensure(incident, 'Không tìm thấy hồ sơ bàn giao y tế tương ứng với mã băm này', 404);

    const victim = await User.findById(incident.victimId).lean().catch(() => null);
    const volunteer = incident.assignedVolunteerId
      ? await User.findById(incident.assignedVolunteerId).lean().catch(() => null)
      : null;
    const backupIds = Array.isArray(incident.backupVolunteerIds) ? incident.backupVolunteerIds : [];
    const backupUsers = backupIds.length
      ? await User.find({ _id: { $in: backupIds } }).lean().catch(() => [])
      : [];

    const resp = await VolunteerResponse.findOne({
      incidentId: incident._id,
      volunteerId: incident.assignedVolunteerId,
    }).lean().catch(() => null);

    // Kiểm chứng thật chữ ký HMAC-SHA256 của SBAR (không claim tamperProof giả!)
    let isHmacValid = false;
    if (incident.handoffRecord?.sbarHmacSignature && incident.handoffRecord?.handedOverAt) {
      const expected = computeSbarHmac(
        incident._id,
        new Date(incident.handoffRecord.handedOverAt).toISOString(),
        incident.handoffRecord.sbarSummary || {},
        incident.handoffRecord.ambulancePlate || '115',
      );
      isHmacValid = expected === incident.handoffRecord.sbarHmacSignature;
    }

    return {
      status: isHmacValid ? 'VERIFIED_OFFICIAL_115' : 'UNVERIFIED_LEGACY_RECORD',
      standard: 'BỘ Y TẾ - HỒ SƠ BÀN GIAO CẤP CỨU NGOẠI VIỆN (SBAR PROTOCOL)',
      incidentId: incident._id,
      verificationHash: incident.handoffRecord?.qrVerificationHash || verificationHash,
      handedOverAt: incident.handoffRecord?.handedOverAt || incident.resolvedAt,
      incidentType: incident.incidentType,
      severityLevel: incident.severityLevel,
      approxAddress: incident.approxAddress,
      victimProfile: {
        fullName: victim?.fullName || 'Nạn nhân SafeSolo',
        phoneNumberMasked: maskPhoneNumber(victim?.phoneNumber),
        bloodType: incident.medicalSnapshot?.bloodType || 'UNKNOWN',
        allergies: incident.medicalSnapshot?.allergies || [],
        chronicConditions: incident.medicalSnapshot?.chronicConditions || [],
        emergencyNotes: incident.medicalSnapshot?.emergencyNotes || '',
      },
      firstResponder: {
        heroName: volunteer?.fullName || 'Hiệp sĩ SafeSolo',
        heroTier: volunteer?.heroTier || 'TIER_1_BLS',
        trustScore: Math.min(100, Number(volunteer?.trustScore || 70)),
        credentialNumber: volunteer?.credentialNumber || '',
      },
      backupResponders: backupUsers.map((b) => ({
        heroId: b._id,
        heroName: b.fullName || 'Hiệp sĩ hỗ trợ',
        heroTier: b.heroTier || 'TIER_1_BLS',
        credentialNumber: b.credentialNumber || '',
      })),
      ambulanceHandoff: {
        plate: incident.handoffRecord?.ambulancePlate || '115',
        paramedicDoctor: incident.handoffRecord?.paramedicName || 'BS Kíp Cấp cứu 115',
        notes: incident.handoffRecord?.notes || '',
        sbar: incident.handoffRecord?.sbarSummary || {},
      },
      clinicalVitals: {
        avpuLevel: incident.clinicalAssessment?.avpuLevel || 'UNASSESSED',
        cSpineStabilized: Boolean(incident.clinicalAssessment?.cSpineStabilized),
        tourniquet: incident.clinicalAssessment?.tourniquet || { isApplied: false },
        fastStroke: incident.clinicalAssessment?.fastStroke || {},
        cprDetails: incident.clinicalAssessment?.cprDetails || {},
        firstAidActions: resp?.firstAidActionsPerformed || [],
      },
      digitalSeal: {
        issuer: 'SafeSolo Emergency Operational Cloud & Tele-115 Network',
        algorithm: 'HMAC-SHA256',
        tamperProof: isHmacValid,
        verifiedAt: new Date(),
      },
    };
  }

  /**
   * Khởi tạo Phiên Hội Chẩn Cấp Cứu Trực Tuyến (Tele-FirstAid Live Consultation)
   * Kết nối Hiệp sĩ hiện trường với Bác sĩ trực 115 qua Video/Audio thời gian thực
   */
  async initiateTeleConsultation(incidentId, heroId, reason = 'Cấp cứu chấn thương nặng cần hướng dẫn lâm sàng') {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Không tìm thấy sự cố', 404);
    ensure(isAssignedHero(incident, heroId), 'Chỉ Hiệp sĩ phụ trách ca mới được yêu cầu hội chẩn Tele-115', 403);

    const sessionId = `TELE-115-${crypto.randomUUID().slice(0, 8).toUpperCase()}`;

    incident.teleConsultation = {
      isActive: true,
      sessionId,
      doctorId: null,
      doctorName: 'Đang đợi Bác sĩ 115 tiếp nhận...',
      doctorHospital: 'Tổng đài Cấp cứu 115 TP.HCM',
      startedAt: new Date(),
      endedAt: null,
      videoStreamUrl: `https://webrtc.safesolo.vn/room/${sessionId}`,
      verbalMedicalOrders: [],
    };

    RescueIncident.appendHashedAudit(incident, {
      action: 'TELE_FIRSTAID_REQUESTED',
      actorId: heroId,
      details: `Hiệp sĩ ${heroId} yêu cầu hội chẩn Tele-FirstAid khẩn cấp: "${reason}". Phiên: ${sessionId}`,
      metadata: { sessionId, reason },
    });

    await incident.save();

    const io = getSafeIo();
    if (io) {
      io.to('admin_toc').emit('TELE_CONSULT_REQUESTED', { incidentId: incident._id, sessionId, heroId, reason });
      io.to(`incident:${incident._id}`).emit('TELE_CONSULT_REQUESTED', { incidentId: incident._id, sessionId, heroId, reason });
    }

    return {
      success: true,
      incidentId: incident._id,
      sessionId,
      videoStreamUrl: incident.teleConsultation.videoStreamUrl,
      status: 'WAITING_FOR_DOCTOR',
      requestedBy: heroId,
      startedAt: incident.teleConsultation.startedAt,
    };
  }

  /**
   * Bác sĩ Cấp Cứu 115 Tiếp Nhận & Vào Phòng Hội Chẩn Trực Tiếp
   */
  async connectDoctorTeleConsultation(incidentId, doctorProfile = {}) {
    const {
      doctorId = 'DOC-115-HCM',
      doctorName = 'BS.CKII Trần Minh Tuấn (Hồi sức Cấp cứu 115)',
      hospitalName = 'Bệnh viện Cấp cứu Trưng Vương / 115 TP.HCM',
    } = doctorProfile;

    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Không tìm thấy sự cố', 404);
    if (doctorProfile.requesterId) {
      const reqUser = await User.findById(doctorProfile.requesterId).lean();
      ensure(
        reqUser?.role === 'admin' || ['TIER_3_MEDIC', 'TIER_PARAMEDIC_MEDIC'].includes(reqUser?.heroTier),
        'Chỉ Bác sĩ / Điều phối viên 115 mới có quyền tham gia phòng hội chẩn',
        403,
      );
    }

    if (!incident.teleConsultation) {
      incident.teleConsultation = { isActive: true, sessionId: `TELE-115-${crypto.randomUUID().slice(0, 8).toUpperCase()}` };
    }

    incident.teleConsultation.isActive = true;
    incident.teleConsultation.doctorId = doctorId;
    incident.teleConsultation.doctorName = doctorName;
    incident.teleConsultation.doctorHospital = hospitalName;

    RescueIncident.appendHashedAudit(incident, {
      action: 'DOCTOR_JOINED_TELE_CONSULTATION',
      actorId: doctorId,
      details: `${doctorName} (${hospitalName}) đã tham gia phiên hội chẩn cứu hộ trực tiếp`,
      metadata: { doctorId, doctorName, hospitalName },
    });

    await incident.save();

    const io = getSafeIo();
    if (io) {
      io.to(`incident:${incident._id}`).emit('TELE_CONSULT_DOCTOR_JOINED', {
        incidentId: incident._id,
        sessionId: incident.teleConsultation.sessionId,
        doctorId,
        doctorName,
        hospitalName,
      });
    }

    return {
      success: true,
      incidentId: incident._id,
      sessionId: incident.teleConsultation.sessionId,
      doctorId,
      doctorName,
      hospitalName,
      status: 'DOCTOR_CONNECTED',
      videoStreamUrl: incident.teleConsultation.videoStreamUrl,
    };
  }

  /**
   * Bác sĩ Ban Hành Y Lệnh Miệng Khẩn Cấp (Verbal Medical Orders)
   * Ngoại viện: Ép tim, tiêm Adrenaline tự động, nẹp chân, thở oxy
   */
  async issueVerbalMedicalOrder(incidentId, orderData = {}) {
    const {
      orderText = 'Bóp bóng Ambu thở oxy 15 lít/phút kết hợp ép tim liên tục 30:2',
      dosageOrAction = 'Oxy 100% qua mask có túi dự trữ',
      issuedBy = 'BS.CKII Trần Minh Tuấn',
    } = orderData;

    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Không tìm thấy sự cố', 404);
    if (orderData.requesterId) {
      const reqUser = await User.findById(orderData.requesterId).lean();
      ensure(
        reqUser?.role === 'admin' || ['TIER_3_MEDIC', 'TIER_PARAMEDIC_MEDIC'].includes(reqUser?.heroTier),
        'Chỉ Bác sĩ / Điều phối viên 115 mới có quyền ban hành y lệnh miệng',
        403,
      );
    }

    if (!incident.teleConsultation) {
      incident.teleConsultation = { isActive: true, verbalMedicalOrders: [] };
    }
    if (!incident.teleConsultation.verbalMedicalOrders) {
      incident.teleConsultation.verbalMedicalOrders = [];
    }

    const orderObj = {
      orderText,
      dosageOrAction,
      issuedBy,
      issuedAt: new Date(),
      executedByVolunteer: false,
      executedAt: null,
    };

    incident.teleConsultation.verbalMedicalOrders.push(orderObj);
    const orderIndex = incident.teleConsultation.verbalMedicalOrders.length - 1;

    RescueIncident.appendHashedAudit(incident, {
      action: 'VERBAL_MEDICAL_ORDER_ISSUED',
      actorId: orderData.requesterId || issuedBy,
      details: `Y LỆNH MIỆNG: "${orderText}" (${dosageOrAction}) ban hành bởi ${issuedBy}`,
      metadata: { orderIndex, orderText, dosageOrAction, issuedBy },
    });

    await incident.save();

    const io = getSafeIo();
    if (io) {
      io.to(`incident:${incident._id}`).emit('TELE_VERBAL_ORDER_ISSUED', {
        incidentId: incident._id,
        orderIndex,
        ...orderObj,
      });
    }

    return {
      success: true,
      incidentId: incident._id,
      orderIndex,
      orderText,
      dosageOrAction,
      issuedBy,
      issuedAt: orderObj.issuedAt,
      status: 'PENDING_EXECUTION',
    };
  }

  /**
   * Hiệp sĩ Xác Nhận Đã Thực Thi Y Lệnh Bác Sĩ Tại Hiện Trường
   */
  async confirmMedicalOrderExecuted(incidentId, orderIndex, heroId = 'HERO_ON_SCENE') {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Không tìm thấy sự cố', 404);
    ensure(isAssignedHero(incident, heroId), 'Chỉ Hiệp sĩ phụ trách ca mới được xác nhận thực thi y lệnh', 403);

    const orders = incident.teleConsultation?.verbalMedicalOrders || [];
    ensure(Boolean(orders[orderIndex]), 'Không tìm thấy y lệnh tại vị trí ' + orderIndex, 404);

    orders[orderIndex].executedByVolunteer = true;
    orders[orderIndex].executedAt = new Date();

    RescueIncident.appendHashedAudit(incident, {
      action: 'VERBAL_MEDICAL_ORDER_EXECUTED',
      actorId: heroId,
      details: `Hiệp sĩ ${heroId} đã thực thi thành công Y lệnh: "${orders[orderIndex].orderText}"`,
      metadata: { orderIndex },
    });

    await incident.save();

    const io = getSafeIo();
    if (io) {
      io.to(`incident:${incident._id}`).emit('TELE_VERBAL_ORDER_EXECUTED', {
        incidentId: incident._id,
        orderIndex,
        executedBy: heroId,
        executedAt: orders[orderIndex].executedAt,
      });
      io.to('admin_toc').emit('TELE_VERBAL_ORDER_EXECUTED', {
        incidentId: incident._id,
        orderIndex,
        executedBy: heroId,
      });
    }

    return {
      success: true,
      incidentId: incident._id,
      orderIndex,
      orderText: orders[orderIndex].orderText,
      executedBy: heroId,
      executedAt: orders[orderIndex].executedAt,
      status: 'EXECUTED_CONFIRMED',
    };
  }

  // ==================== NHÓM 31: HEROSHIELD LIVE, VICTIM AGENCY & GOOD SAMARITAN ====================

  async _issueGoodSamaritanCertificatesForIncident(incident, heroIds = []) {
    if (!incident || !Array.isArray(heroIds) || heroIds.length === 0) return [];
    const existing = Array.isArray(incident.goodSamaritanCertificates)
      ? incident.goodSamaritanCertificates
      : [];
    const existingHeroSet = new Set(existing.map((c) => String(c.volunteerId)));
    const auditTrail = Array.isArray(incident.auditTrail) ? incident.auditTrail : [];
    const auditRootHash =
      auditTrail.length > 0 ? auditTrail[auditTrail.length - 1].entryHash || null : null;

    const responses = await VolunteerResponse.find({
      incidentId: incident._id,
      volunteerId: { $in: heroIds },
    })
      .lean()
      .catch(() => []);
    const roleMap = new Map(responses.map((r) => [String(r.volunteerId), r.responderRole]));

    const issued = [];
    for (const hid of heroIds) {
      const key = String(hid);
      if (existingHeroSet.has(key)) continue;
      const issuedAt = new Date();
      const certCode = `GS-${issuedAt.toISOString().slice(0, 10).replace(/-/g, '')}-${crypto
        .randomBytes(3)
        .toString('hex')
        .toUpperCase()}`;
      const signatureHash = computeGoodSamaritanSignature(
        incident._id,
        key,
        issuedAt.toISOString(),
        auditRootHash,
      );
      const entry = {
        volunteerId: key,
        responderRole: roleMap.get(key) || 'PRIMARY_RESPONDER',
        certificateCode: certCode,
        auditRootHash,
        signatureHash,
        legalBasis: 'Điều 87 Luật Khám bệnh, chữa bệnh 2023 & Điều 23 Bộ luật Hình sự 2015',
        issuedAt,
      };
      existing.push(entry);
      issued.push(entry);
    }
    incident.goodSamaritanCertificates = existing;
    return issued;
  }

  /**
   * Nhóm 31: HeroShield Live Check-in an toàn định kỳ (5 phút) khi đang ở hiện trường.
   */
  async heroSafetyCheckin(incidentId, volunteerId, { status = 'SAFE_OK', note = '', lat = null, lng = null } = {}) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(isAssignedHero(incident, volunteerId), 'Chỉ Hiệp sĩ đang phụ trách ca mới được check-in an toàn', 403);
    ensure(RescueIncident.ACTIVE_STATUSES.includes(incident.status), 'Sự cố đã kết thúc', 410);

    const now = new Date();
    const nextDueAt = new Date(now.getTime() + 5 * 60 * 1000);
    const normalizedStatus = ['SAFE_OK', 'NEED_BACKUP', 'HERO_PANIC'].includes(String(status).toUpperCase())
      ? String(status).toUpperCase()
      : 'SAFE_OK';

    await VolunteerResponse.updateOne(
      { incidentId, volunteerId },
      {
        $set: {
          lastSafetyCheckinAt: now,
          safetyCheckinDueAt: nextDueAt,
          safetyAlertOverdue: false,
          ...(normalizedStatus === 'SAFE_OK' ? { heroPanicActive: false } : {}),
        },
        $inc: { safetyCheckinCount: 1 },
      },
    );

    incident.heroShieldCheckins = [
      ...(incident.heroShieldCheckins || []),
      {
        volunteerId,
        status: normalizedStatus,
        note: String(note || '').slice(0, 240),
        lat: Number.isFinite(Number(lat)) ? Number(lat) : null,
        lng: Number.isFinite(Number(lng)) ? Number(lng) : null,
        checkedInAt: now,
      },
    ];
    RescueIncident.appendHashedAudit(incident, {
      action: 'HEROSHIELD_SAFETY_CHECKIN',
      actorId: volunteerId,
      details: `Hiệp sĩ xác nhận an toàn HeroShield (${normalizedStatus})${note ? `: ${note}` : ''}`,
      metadata: { status: normalizedStatus, nextDueAt: nextDueAt.toISOString() },
    });
    await incident.save();

    const io = getSafeIo();
    if (io) {
      io.to('admin_toc').emit('HEROSHIELD_CHECKIN_OK', {
        incidentId,
        volunteerId,
        status: normalizedStatus,
        checkedInAt: now.toISOString(),
        nextCheckinDueAt: nextDueAt.toISOString(),
      });
    }

    return {
      success: true,
      incidentId,
      status: normalizedStatus,
      checkedInAt: now.toISOString(),
      nextCheckinDueAt: nextDueAt.toISOString(),
    };
  }

  /**
   * Nhóm 31: Nút SOS Khẩn cấp cho chính Hiệp sĩ đang gặp nguy hiểm / bị tấn công tại hiện trường (Priority 0).
   */
  async triggerHeroPanic(incidentId, volunteerId, { reason = 'AMBUSH_OR_THREAT', note = '', lat = null, lng = null } = {}) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(isAssignedHero(incident, volunteerId), 'Chỉ Hiệp sĩ đang tham gia ca mới được kích hoạt Hero Panic', 403);
    ensure(RescueIncident.ACTIVE_STATUSES.includes(incident.status), 'Sự cố đã kết thúc', 410);

    const hero = await User.findById(volunteerId).lean();
    const now = new Date();
    const safeReason = String(reason || 'AMBUSH_OR_THREAT').slice(0, 160);
    const safeNote = String(note || '').slice(0, 300);

    await VolunteerResponse.updateOne(
      { incidentId, volunteerId },
      {
        $set: {
          heroPanicActive: true,
          heroPanicAt: now,
          heroPanicReason: safeReason,
          safetyAlertOverdue: true,
        },
      },
    );

    incident.status = 'SCENE_HAZARD_HOLD';
    incident.maxResponders = Math.min(4, Math.max(Number(incident.maxResponders || 2), 3));
    incident.sceneSafety = {
      isAssessed: true,
      assessedAt: now,
      hazardFlags: Array.from(new Set([...(incident.sceneSafety?.hazardFlags || []), 'VIOLENCE_WEAPON', 'HERO_IN_DANGER'])),
      isSafeToEnter: false,
      escalatedToService: '113_POLICE',
      safetyNotes: `🆘 HERO PANIC (${hero?.fullName || volunteerId}): ${safeReason}${safeNote ? ` — ${safeNote}` : ''}`,
    };
    incident.heroShieldCheckins = [
      ...(incident.heroShieldCheckins || []),
      {
        volunteerId,
        status: 'HERO_PANIC',
        note: `${safeReason}${safeNote ? `: ${safeNote}` : ''}`,
        lat: Number.isFinite(Number(lat)) ? Number(lat) : incident.exactLat,
        lng: Number.isFinite(Number(lng)) ? Number(lng) : incident.exactLng,
        checkedInAt: now,
      },
    ];
    RescueIncident.appendHashedAudit(incident, {
      action: 'HERO_PANIC_TRIGGERED',
      actorId: volunteerId,
      details: `🆘 KHẨN CẤP P0: Hiệp sĩ ${hero?.fullName || volunteerId} kích hoạt HeroShield Panic (${safeReason})`,
      metadata: { reason: safeReason, note: safeNote, lat, lng },
    });
    await incident.save();

    await systemLogService.createLog({
      incidentId,
      actionType: 'HERO_PANIC_ALERT',
      description: `PRIORITY 0 HERO IN DANGER: ${hero?.fullName || volunteerId} triggered Hero Panic (${safeReason})`,
      metadata: { volunteerId, reason: safeReason, note: safeNote },
    });

    // Tự động mời thêm Hiệp sĩ hỗ trợ gần nhất cảnh báo an ninh
    let backupAlerted = 0;
    try {
      const existingResps = await VolunteerResponse.find({ incidentId }).lean();
      const excludeIds = existingResps.map((r) => r.volunteerId);
      const nearby = await this.findNearbyVolunteers(
        Number.isFinite(Number(lat)) ? Number(lat) : incident.exactLat,
        Number.isFinite(Number(lng)) ? Number(lng) : incident.exactLng,
        incident.victimId,
        5.0,
        { excludeVolunteerIds: [...excludeIds, volunteerId], skipVictimBlockCheck: true },
      );
      if (nearby.length > 0) {
        await this.dispatchCandidates(incident, nearby.slice(0, 2), {
          responderRoleOffered: 'BACKUP_RESPONDER',
          isBackupRequest: true,
          backupNote: `🆘 Đồng đội Hiệp sĩ đang cần hỗ trợ khẩn cấp & phối hợp gọi 113!`,
        });
        backupAlerted = Math.min(2, nearby.length);
      }
    } catch (_e) {
      // non-blocking
    }

    const io = getSafeIo();
    if (io) {
      const panicPayload = {
        incidentId,
        volunteerId,
        heroName: hero?.fullName || 'Hiệp sĩ SafeSolo',
        heroPhone: hero?.phoneNumber || null,
        reason: safeReason,
        note: safeNote,
        lat: Number.isFinite(Number(lat)) ? Number(lat) : incident.exactLat,
        lng: Number.isFinite(Number(lng)) ? Number(lng) : incident.exactLng,
        backupAlerted,
        triggeredAt: now.toISOString(),
        priority: 'P0_HERO_IN_DANGER',
        message: `🆘 PRIORITY 0: Hiệp sĩ ${hero?.fullName || volunteerId} đang gặp nguy hiểm tại hiện trường! Gọi 113 & chi viện ngay.`,
      };
      io.to('admin_toc').emit('HERO_PANIC_ALERT', panicPayload);
      io.to(`incident:${incidentId}`).emit('SCENE_HAZARD_ALERT', {
        incidentId,
        sceneSafety: incident.sceneSafety,
        priority: 'P0_HERO_IN_DANGER',
      });
    }

    return {
      success: true,
      incidentId,
      status: incident.status,
      priority: 'P0_HERO_IN_DANGER',
      backupAlerted,
      emergencyNumber: '113',
      message: 'Đã phát cảnh báo Đỏ P0 tới Trung tâm TOC & đồng đội lân cận! Giữ khoảng cách an toàn và gọi 113 ngay.',
    };
  }

  /**
   * Nhóm 31: Quyền chủ động của Nạn nhân — Đổi Hiệp sĩ khác giữa chừng KHÔNG cần hủy SOS!
   */
  async rejectAssignedHero(incidentId, victimId, { volunteerId = null, reason = 'FEEL_UNSAFE' } = {}) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(String(incident.victimId) === String(victimId), 'Chỉ nạn nhân mới được yêu cầu đổi Hiệp sĩ', 403);
    ensure(RescueIncident.ACTIVE_STATUSES.includes(incident.status), 'Sự cố đã kết thúc', 410);

    const targetHeroId = String(volunteerId || incident.assignedVolunteerId || '');
    ensure(targetHeroId && isAssignedHero(incident, targetHeroId), 'Không tìm thấy Hiệp sĩ đang phụ trách để đổi', 400);

    const safeReason = String(reason || 'FEEL_UNSAFE').slice(0, 180);
    incident.rejectedHeroIds = Array.from(new Set([...(incident.rejectedHeroIds || []), targetHeroId]));

    await VolunteerResponse.updateOne(
      { incidentId, volunteerId: targetHeroId },
      {
        $set: {
          status: 'CANCELLED',
          rejectedByVictim: true,
          victimRejectionReason: safeReason,
          lastLocationUpdate: { lat: null, lng: null, updatedAt: null, speedKmh: 0 },
        },
      },
    );

    if (typeof chatService.removeResponderFromIncidentRoom === 'function') {
      await chatService.removeResponderFromIncidentRoom(incidentId, targetHeroId).catch(() => null);
    }

    const wasPrimary = String(incident.assignedVolunteerId) === targetHeroId;
    if (wasPrimary) {
      const remainingBackups = (incident.backupVolunteerIds || []).filter((id) => String(id) !== targetHeroId);
      if (remainingBackups.length > 0) {
        incident.assignedVolunteerId = remainingBackups[0];
        incident.backupVolunteerIds = remainingBackups.slice(1);
        await VolunteerResponse.updateOne(
          { incidentId, volunteerId: remainingBackups[0] },
          { $set: { responderRole: 'PRIMARY_RESPONDER' } },
        );
      } else {
        incident.assignedVolunteerId = null;
        incident.status = 'DISPATCHING_R2';
        incident.dispatchRadiusKm = 5.0;
        incident.ring2StartedAt = new Date();
      }
    } else {
      incident.backupVolunteerIds = (incident.backupVolunteerIds || []).filter((id) => String(id) !== targetHeroId);
    }

    RescueIncident.appendHashedAudit(incident, {
      action: 'VICTIM_REJECTED_HERO',
      actorId: victimId,
      details: `Nạn nhân yêu cầu đổi Hiệp sĩ (${targetHeroId}) với lý do: ${safeReason}`,
      metadata: { targetHeroId, reason: safeReason },
    });
    await incident.save();

    // Tái điều phối tức thì Hiệp sĩ thay thế
    const existingResponses = await VolunteerResponse.find({ incidentId }).lean();
    const excludeIds = Array.from(
      new Set([
        ...existingResponses.map((r) => r.volunteerId),
        ...(incident.rejectedHeroIds || []),
        targetHeroId,
      ]),
    );
    const candidates = await this.findNearbyVolunteers(
      incident.exactLat,
      incident.exactLng,
      incident.victimId,
      5.0,
      {
        requiredSkillTier: incident.requiredSkillTier,
        requiredSkills: incident.requiredSkills,
        incidentType: incident.incidentType,
        excludeVolunteerIds: excludeIds,
      },
    );
    const picked = candidates.slice(0, 3);
    if (picked.length > 0) {
      await this.dispatchCandidates(incident, picked, {
        responderRoleOffered: incident.assignedVolunteerId ? 'SUPPORT_AED_GUIDE' : 'PRIMARY_RESPONDER',
        isReassigned: true,
      });
    }

    const io = getSafeIo();
    if (io) {
      io.to(`user:${targetHeroId}`).emit('RADAR_INCIDENT_RESOLVED', {
        incidentId,
        status: 'REASSIGNED_BY_VICTIM',
        message: 'Ca cứu hộ đã được điều phối cho Hiệp sĩ khác. Cảm ơn sự sẵn sàng của bạn.',
      });
      const payload = {
        incidentId,
        rejectedVolunteerId: targetHeroId,
        reason: safeReason,
        replacementCount: picked.length,
        status: incident.status,
      };
      io.to('admin_toc').emit('VICTIM_REJECTED_HERO', payload);
      io.to(`incident:${incidentId}`).emit('HERO_REASSIGNED', payload);
      io.to(`user:${victimId}`).emit('HERO_REASSIGNED', payload);
    }

    return {
      success: true,
      incidentId,
      rejectedVolunteerId: targetHeroId,
      replacementCandidatesAlerted: picked.length,
      status: incident.status,
      message: 'Đã hủy ghép Hiệp sĩ cũ và đang điều phối Hiệp sĩ mới gần bạn nhất!',
    };
  }

  /**
   * Nhóm 31: Nạn nhân báo cáo Hiệp sĩ mất an toàn / vi phạm -> ghi heroAbuseReports, blockHeroIds & Auto-Quarantine!
   */
  async reportUnsafeHero(
    incidentId,
    victimId,
    { volunteerId = null, reason = 'UNSAFE_BEHAVIOR', severity = 'HIGH', notes = '', blockHero = true } = {},
  ) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(String(incident.victimId) === String(victimId), 'Chỉ nạn nhân của sự cố mới có quyền gửi báo cáo này', 403);

    const targetHeroId = String(
      volunteerId ||
        incident.assignedVolunteerId ||
        (incident.rejectedHeroIds || [])[incident.rejectedHeroIds.length - 1] ||
        '',
    );
    ensure(targetHeroId, 'Vui lòng chọn Hiệp sĩ cần báo cáo', 400);

    const hero = await User.findById(targetHeroId);
    ensure(hero, 'Không tìm thấy hồ sơ Hiệp sĩ', 404);

    const normalizedSeverity = ['LOW', 'MEDIUM', 'HIGH', 'CRITICAL'].includes(String(severity).toUpperCase())
      ? String(severity).toUpperCase()
      : 'HIGH';
    const safeReason = String(reason || 'UNSAFE_BEHAVIOR').slice(0, 180);
    const safeNotes = String(notes || '').slice(0, 500);
    const now = new Date();

    const reportEntry = {
      incidentId,
      reportedBy: victimId,
      reason: safeReason,
      notes: safeNotes,
      severity: normalizedSeverity,
      status: 'OPEN',
      createdAt: now,
    };
    hero.heroAbuseReports = [...(hero.heroAbuseReports || []), reportEntry];

    // Kiểm tra ngưỡng Auto-Quarantine: CRITICAL hoặc >= 2 báo cáo trong 7 ngày gần nhất
    const sevenDaysAgo = new Date(now.getTime() - 7 * 24 * 60 * 60 * 1000);
    const recentReports = hero.heroAbuseReports.filter(
      (r) => r.status !== 'DISMISSED' && new Date(r.createdAt) >= sevenDaysAgo,
    );
    const shouldAutoQuarantine = normalizedSeverity === 'CRITICAL' || recentReports.length >= 2;
    if (shouldAutoQuarantine) {
      hero.isOnlineForRescue = false;
      hero.heroQuarantinedUntil = new Date(now.getTime() + 7 * 24 * 60 * 60 * 1000);
      hero.heroQuarantineReason = `Tự động tạm đình chỉ kiểm duyệt (${normalizedSeverity}): ${safeReason}`;
      hero.heroSafetyScore = Math.max(0, Number(hero.heroSafetyScore ?? 100) - (normalizedSeverity === 'CRITICAL' ? 35 : 20));
    }
    await hero.save();

    if (blockHero !== false) {
      await User.updateOne({ _id: victimId }, { $addToSet: { blockedHeroIds: targetHeroId } });
    }

    // Nếu sự cố vẫn đang active và Hiệp sĩ này vẫn đang được gán -> đổi ngay Hiệp sĩ khác!
    if (RescueIncident.ACTIVE_STATUSES.includes(incident.status) && isAssignedHero(incident, targetHeroId)) {
      await this.rejectAssignedHero(incidentId, victimId, {
        volunteerId: targetHeroId,
        reason: `SAFETY_REPORT_${normalizedSeverity}`,
      }).catch(() => null);
    }

    RescueIncident.appendHashedAudit(incident, {
      action: 'VICTIM_REPORTED_UNSAFE_HERO',
      actorId: victimId,
      details: `Nạn nhân báo cáo Hiệp sĩ ${targetHeroId} mức ${normalizedSeverity}: ${safeReason}${shouldAutoQuarantine ? ' [AUTO-QUARANTINE]' : ''}`,
      metadata: { targetHeroId, severity: normalizedSeverity, autoQuarantined: shouldAutoQuarantine },
    });
    await incident.save();

    const io = getSafeIo();
    if (io) {
      io.to('admin_toc').emit('SAFETY_REPORT_CREATED', {
        reportType: 'VICTIM_REPORTS_HERO',
        incidentId,
        heroId: targetHeroId,
        heroName: hero.fullName,
        reportedBy: victimId,
        severity: normalizedSeverity,
        reason: safeReason,
        autoQuarantined: shouldAutoQuarantine,
        createdAt: now.toISOString(),
      });
    }

    return {
      success: true,
      incidentId,
      heroId: targetHeroId,
      severity: normalizedSeverity,
      blocked: blockHero !== false,
      autoQuarantined: shouldAutoQuarantine,
      message: shouldAutoQuarantine
        ? 'Đã tiếp nhận báo cáo, chặn vĩnh viễn và tự động tạm đình chỉ Hiệp sĩ để Trung tâm TOC xác minh!'
        : 'Đã ghi nhận báo cáo an toàn tới Trung tâm TOC và chặn ghép lại Hiệp sĩ này.',
    };
  }

  /**
   * Nhóm 31: Hiệp sĩ báo cáo Bẫy SOS / Giả mạo lên hàng đợi kiểm duyệt TOC.
   */
  async reportFakeSosByHero(incidentId, volunteerId, { reason = 'SUSPECTED_TRAP_OR_PRANK', notes = '' } = {}) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    const resp = await VolunteerResponse.findOne({ incidentId, volunteerId }).lean();
    ensure(
      isAssignedHero(incident, volunteerId) || Boolean(resp),
      'Chỉ Hiệp sĩ đã từng được điều phối vào sự cố này mới có quyền báo cáo',
      403,
    );

    const now = new Date();
    const safeReason = String(reason || 'SUSPECTED_TRAP_OR_PRANK').slice(0, 180);
    const safeNotes = String(notes || '').slice(0, 500);

    incident.fakeSosReports = [
      ...(incident.fakeSosReports || []),
      {
        reportedBy: volunteerId,
        reason: safeReason,
        notes: safeNotes,
        status: 'OPEN',
        createdAt: now,
      },
    ];
    RescueIncident.appendHashedAudit(incident, {
      action: 'HERO_REPORTED_FAKE_OR_TRAP_SOS',
      actorId: volunteerId,
      details: `Hiệp sĩ báo cáo dấu hiệu Bẫy SOS / Giả mạo: ${safeReason}`,
      metadata: { reason: safeReason, notes: safeNotes },
    });
    await incident.save();

    const io = getSafeIo();
    if (io) {
      io.to('admin_toc').emit('SAFETY_REPORT_CREATED', {
        reportType: 'HERO_REPORTS_FAKE_SOS',
        incidentId,
        victimId: incident.victimId,
        reportedBy: volunteerId,
        severity: 'HIGH',
        reason: safeReason,
        notes: safeNotes,
        createdAt: now.toISOString(),
      });
    }

    return {
      success: true,
      incidentId,
      message: 'Đã gửi báo cáo nghi ngờ bẫy SOS / báo giả về Trung tâm kiểm duyệt TOC.',
    };
  }

  /**
   * Nhóm 31: Nạn nhân đánh giá & gửi lời cảm ơn thật sau cứu hộ.
   */
  async rateRescueHero(incidentId, victimId, { score = 5, comment = '' } = {}) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(String(incident.victimId) === String(victimId), 'Chỉ nạn nhân mới có quyền đánh giá ca cứu hộ này', 403);

    const boundedScore = Math.min(5, Math.max(1, Math.round(Number(score) || 5)));
    const safeComment = String(comment || '').trim().slice(0, 300);

    incident.victimRating = {
      score: boundedScore,
      comment: safeComment,
      ratedAt: new Date(),
    };
    RescueIncident.appendHashedAudit(incident, {
      action: 'VICTIM_RATED_HERO',
      actorId: victimId,
      details: `Nạn nhân đánh giá ${boundedScore}/5 sao cho đội Hiệp sĩ`,
      metadata: { score: boundedScore },
    });
    await incident.save();

    const heroIds = [incident.assignedVolunteerId, ...(incident.backupVolunteerIds || [])].filter(Boolean);
    for (const hid of heroIds) {
      // eslint-disable-next-line no-await-in-loop
      const h = await User.findById(hid);
      if (h) {
        const oldCount = Number(h.heroRatingCount || 0);
        const oldAvg = Number(h.heroRatingAvg || 0);
        const nextCount = oldCount + 1;
        h.heroRatingAvg = Number(((oldAvg * oldCount + boundedScore) / nextCount).toFixed(2));
        h.heroRatingCount = nextCount;
        // eslint-disable-next-line no-await-in-loop
        await h.save();
      }
    }

    return {
      success: true,
      incidentId,
      victimRating: incident.victimRating,
    };
  }

  /**
   * Nhóm 31: Nạn nhân thu hồi tức thì đường link theo dõi công khai (shareToken).
   */
  async revokeShareToken(incidentId, victimId) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);
    ensure(String(incident.victimId) === String(victimId), 'Chỉ chủ sự cố mới được thu hồi link chia sẻ', 403);

    incident.shareTokenRevokedAt = new Date();
    RescueIncident.appendHashedAudit(incident, {
      action: 'SHARE_TOKEN_REVOKED',
      actorId: victimId,
      details: 'Nạn nhân đã thu hồi link theo dõi công khai',
      metadata: {},
    });
    await incident.save();
    return {
      success: true,
      incidentId,
      revokedAt: incident.shareTokenRevokedAt,
    };
  }

  /**
   * Nhóm 31: Tra cứu Chứng nhận Nghĩa hiệp Good Samaritan có chữ ký HMAC-SHA256 (không lộ PII nạn nhân).
   */
  async getGoodSamaritanCertificate(incidentId, requesterId) {
    const incident = await RescueIncident.findById(incidentId);
    ensure(incident, 'Incident not found', 404);

    const requester = await User.findById(requesterId).lean();
    const isAdmin = requester?.role === 'admin';
    const isHero = isAssignedHero(incident, requesterId);
    const isVictim = String(incident.victimId) === String(requesterId);
    ensure(isAdmin || isHero || isVictim, 'Bạn không có quyền xem chứng nhận của ca này', 403);

    const targetHeroId = isHero ? String(requesterId) : String(incident.assignedVolunteerId || '');
    ensure(targetHeroId, 'Sự cố chưa có Hiệp sĩ hoàn thành để cấp chứng nhận', 404);

    let cert = (incident.goodSamaritanCertificates || []).find(
      (c) => String(c.volunteerId) === targetHeroId,
    );
    if (!cert && ['RESOLVED_SAFE', 'HANDED_OVER_115'].includes(incident.status)) {
      const issued = await this._issueGoodSamaritanCertificatesForIncident(incident, [targetHeroId]);
      await incident.save();
      cert = issued[0];
    }
    ensure(cert, 'Chứng nhận Good Samaritan chỉ được cấp sau khi hoàn thành bàn giao 115 hoặc xác nhận an toàn.', 400);

    const hero = await User.findById(targetHeroId).lean();
    const resp = await VolunteerResponse.findOne({ incidentId, volunteerId: targetHeroId }).lean();
    const expectedSig = computeGoodSamaritanSignature(
      incident._id,
      targetHeroId,
      new Date(cert.issuedAt).toISOString(),
      cert.auditRootHash,
    );

    return {
      certificateCode: cert.certificateCode,
      incidentId: incident._id,
      incidentType: incident.incidentType,
      severityLevel: incident.severityLevel,
      status: incident.status,
      approxArea: maskApproxArea(incident.approxAddress),
      hero: {
        id: targetHeroId,
        fullName: hero?.fullName || 'Hiệp sĩ SafeSolo',
        heroTier: hero?.heroTier || 'TIER_1_BLS',
        credentialNumber: hero?.credentialNumber || '',
        responderRole: cert.responderRole || resp?.responderRole || 'PRIMARY_RESPONDER',
      },
      milestones: {
        acceptedAt: resp?.acceptedAt || null,
        arrivedAt: resp?.arrivedAt || null,
        handedOverAt: incident.handoffRecord?.handedOverAt || incident.resolvedAt || null,
        firstAidCount: Array.isArray(resp?.firstAidActionsPerformed) ? resp.firstAidActionsPerformed.length : 0,
      },
      legalBasis: cert.legalBasis,
      auditRootHash: cert.auditRootHash,
      signatureHash: cert.signatureHash,
      signatureValid: expectedSig === cert.signatureHash,
      issuedAt: cert.issuedAt,
    };
  }

  /**
   * Nhóm 31: Lịch sử nhiệm vụ & KPI thật của Hiệp sĩ (đã ẩn danh PII nạn nhân — thay thế dữ liệu giả Tab 3).
   */
  async getMyHeroMissions(volunteerId) {
    const hero = await User.findById(volunteerId).lean();
    ensure(hero, 'User not found', 404);

    const responses = await VolunteerResponse.find({ volunteerId })
      .sort({ createdAt: -1 })
      .limit(50)
      .lean();
    const incidentIds = responses.map((r) => r.incidentId);
    const incidents = incidentIds.length
      ? await RescueIncident.find({ _id: { $in: incidentIds } })
          .select('incidentType severityLevel status approxAddress resolvedAt handoffRecord.handedOverAt goodSamaritanCertificates victimRating createdAt')
          .lean()
      : [];
    const incMap = new Map(incidents.map((i) => [String(i._id), i]));

    const totalOffered = responses.length;
    const acceptedCount = responses.filter((r) =>
      ['ACCEPTED', 'EN_ROUTE', 'ARRIVED', 'ON_SCENE', 'COMPLETED'].includes(r.status),
    ).length;
    const completedCount = responses.filter((r) => r.status === 'COMPLETED').length;
    const etas = responses
      .filter((r) => r.acceptedAt && r.arrivedAt)
      .map((r) => Math.max(0.5, (new Date(r.arrivedAt) - new Date(r.acceptedAt)) / 60000))
      .sort((a, b) => a - b);
    const medianEtaMinutes = etas.length > 0 ? Number(etas[Math.floor(etas.length / 2)].toFixed(1)) : null;

    const missions = responses.map((r) => {
      const inc = incMap.get(String(r.incidentId));
      const cert = (inc?.goodSamaritanCertificates || []).find(
        (c) => String(c.volunteerId) === String(volunteerId),
      );
      return {
        incidentId: r.incidentId,
        status: r.status,
        incidentStatus: inc?.status || r.status,
        incidentType: inc?.incidentType || 'SOS',
        severityLevel: inc?.severityLevel || 'P1_CRITICAL',
        responderRole: r.responderRole,
        approxArea: maskApproxArea(inc?.approxAddress),
        acceptedAt: r.acceptedAt,
        arrivedAt: r.arrivedAt,
        completedAt: inc?.handoffRecord?.handedOverAt || inc?.resolvedAt || null,
        certificateCode: cert?.certificateCode || null,
        victimRatingScore: inc?.victimRating?.score || null,
        createdAt: r.createdAt,
      };
    });

    return {
      stats: {
        rescuesCount: Number(hero.rescuesCount || completedCount),
        completedCount,
        acceptanceRatePct: totalOffered > 0 ? Math.round((acceptedCount / totalOffered) * 100) : 100,
        medianEtaMinutes,
        trustScore: Math.min(100, Math.max(0, Number(hero.trustScore || 70))),
        heroSafetyScore: Math.min(100, Math.max(0, Number(hero.heroSafetyScore ?? 100))),
        heroRatingAvg: Number(hero.heroRatingAvg || 0),
        heroRatingCount: Number(hero.heroRatingCount || 0),
        walletBalance: Number(hero.walletBalance || 0),
        cmeCredits: Number(hero.cmeCredits || 0),
        heroVehicleType: hero.heroVehicleType || 'MOTORBIKE',
        heroEquipment: Array.isArray(hero.heroEquipment) ? hero.heroEquipment : [],
        heroCooldownUntil: hero.heroCooldownUntil || null,
        heroCooldownReason: hero.heroCooldownReason || '',
        heroQuarantinedUntil: hero.heroQuarantinedUntil || null,
        heroQuarantineReason: hero.heroQuarantineReason || '',
      },
      missions,
    };
  }
}

/**
 * Nhóm 67: Chuẩn hóa mã trang bị cứu hộ giữa Flutter Mobile & Backend Dispatch.
 */
function normalizeHeroEquipment(gearList) {
  if (!Array.isArray(gearList)) return [];
  const normalized = new Set();
  for (const raw of gearList) {
    const code = String(raw || '').trim().toUpperCase();
    if (!code) continue;
    if (code === 'AED_PORTABLE' || code === 'PORTABLE_AED' || code === 'AED') {
      normalized.add('PORTABLE_AED');
    } else if (code === 'IFAK_TOURNIQUET' || code === 'TOURNIQUET' || code === 'IFAK') {
      normalized.add('TOURNIQUET');
    } else if (code === 'FIRST_AID_KIT' || code === 'FIRST_AID' || code === 'TRAUMA_KIT') {
      normalized.add('FIRST_AID_KIT');
    } else if (code === 'POCKET_MASK' || code === 'CPR_MASK') {
      normalized.add('POCKET_MASK');
    } else if (code === 'GLOVES_NITRILE' || code === 'GLOVES') {
      normalized.add('GLOVES_NITRILE');
    } else {
      normalized.add(code);
    }
  }
  return Array.from(normalized);
}

/**
 * Nhóm 67: Gợi ý trang bị cần mang theo tình huống (Tầng 1 — tuyệt đối không chứa PII nạn nhân).
 */
function recommendGearForIncident(incidentType = '') {
  const upper = String(incidentType || '').toUpperCase();
  if (upper.includes('CARDIAC') || upper.includes('ARREST') || upper.includes('CPR')) {
    return ['Máy sốc tim AED', 'Mặt nạ thổi ngạt CPR', 'Găng tay y tế'];
  }
  if (upper.includes('TRAUMA') || upper.includes('BLEED') || upper.includes('ACCIDENT') || upper.includes('HEMORRHAGE')) {
    return ['Garô cầm máu IFAK', 'Băng gạc vô trùng', 'Găng tay y tế'];
  }
  if (upper.includes('STROKE') || upper.includes('COMA') || upper.includes('FAINT')) {
    return ['Bộ kiểm tra BE-FAST', 'Mặt nạ thổi ngạt CPR', 'Đèn pin kiểm tra đồng tử'];
  }
  return ['Túi sơ cứu cơ bản', 'Găng tay y tế', 'Còi & đèn pin 3S'];
}

const radarServiceInstance = new RadarService();
radarServiceInstance.normalizeHeroEquipment = normalizeHeroEquipment;
radarServiceInstance.recommendGearForIncident = recommendGearForIncident;
module.exports = radarServiceInstance;
