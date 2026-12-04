const crypto = require('crypto');
const mongoose = require('mongoose');

const VolunteerResponseSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    incidentId: { type: String, required: true, index: true },
    volunteerId: { type: String, required: true, index: true },
    status: {
      type: String,
      enum: [
        'ALERTED', // Đã nhận push báo động đỏ
        'ACCEPTED', // Đã trượt nhận nhiệm vụ
        'EN_ROUTE', // Đang phóng xe tới hiện trường
        'ARRIVED', // Đã đến hiện trường (< 25m)
        'ON_SCENE', // Đang thực hiện sơ cứu tại hiện trường
        'REJECTED', // Chủ động từ chối (0 phạt điểm)
        'ABORTED_SAFE', // Hủy ca an toàn trên đường đi để tái điều phối ngay
        'CANCELLED', // Sự cố bị hủy hoặc đóng bởi nạn nhân / TOC
        'TIMEOUT', // Hết 30s không phản hồi
        'ABANDONED_TIMEOUT', // Bị thu hồi và phạt do đứng im > 45s/75s
        'COMPLETED', // Hoàn thành bàn giao an toàn
      ],
      default: 'EN_ROUTE',
      index: true,
    },

    // Vai trò trong Tổ ứng cứu (Multi-Hero P1 Role Split & Nhóm 35 Probation Shadow)
    responderRole: {
      type: String,
      enum: [
        'PRIMARY_RESPONDER',
        'SUPPORT_AED_GUIDE',
        'SUPPORT_AED_RUNNER',
        'BACKUP_RESPONDER',
        'CO_RESPONDER_SHADOW',
      ],
      default: 'PRIMARY_RESPONDER',
    },

    // Thông số Chuyên môn tại thời điểm điều phối
    heroTierAtDispatch: { type: String, default: 'TIER_1_BLS' },
    skillMatchScore: { type: Number, default: 100 },

    // Bảo vệ pháp lý Good Samaritan Shield (Luật KCB 2023)
    goodSamaritanAgreementSigned: { type: Boolean, default: true },
    signedAt: { type: Date, default: Date.now },

    // Ghi nhận sơ cấp cứu thực tế tại hiện trường
    firstAidActionsPerformed: [
      {
        actionType: {
          type: String,
          enum: [
            'CPR',
            'TOURNIQUET_HEMOSTASIS',
            'AIRWAY_RECOVERY',
            'RECOVERY_POSITION',
            'AED_SHOCK',
            'FRACTURE_SPLINT',
            'C_SPINE_STABILIZE',
            'TELE_FIRSTAID_CALL',
            'OTHER',
          ],
        },
        startedAt: { type: Date, default: Date.now },
        durationSeconds: { type: Number, default: 0 },
        notes: { type: String, default: '' },
      },
    ],

    etaSeconds: { type: Number, default: null },
    distanceMeters: { type: Number, default: null },

    // Tọa độ cập nhật cuối cùng của Hiệp sĩ khi di chuyển
    lastLocationUpdate: {
      lat: { type: Number, default: null },
      lng: { type: Number, default: null },
      updatedAt: { type: Date, default: null },
      speedKmh: { type: Number, default: 0 },
    },

    rejectionReason: { type: String, default: null },
    abortReason: { type: String, default: null },
    declinedAt: { type: Date, default: null },
    acceptedAt: { type: Date, default: null },
    arrivedAt: { type: Date, default: null },

    // Nhóm 31: HeroShield Live Safety Session & Watchdog trên hiện trường
    safetyCheckinDueAt: { type: Date, default: null, index: true },
    lastSafetyCheckinAt: { type: Date, default: null },
    safetyCheckinCount: { type: Number, default: 0 },
    safetyAlertOverdue: { type: Boolean, default: false, index: true },
    heroPanicActive: { type: Boolean, default: false, index: true },
    heroPanicAt: { type: Date, default: null },
    heroPanicReason: { type: String, default: '' },
    enRouteWelfarePingAt: { type: Date, default: null },
    aedPickedUpAt: { type: Date, default: null },
    rejectedByVictim: { type: Boolean, default: false },
    victimRejectionReason: { type: String, default: null },
    // Nhóm 35: Chống Fake GPS, Tập sự kèm cặp, Telemetry SLA & Đánh giá 360°
    gpsSpoofFlagsCount: { type: Number, default: 0 },
    lastKnownMockFlag: { type: Boolean, default: false },
    initialDispatchDistanceMeters: { type: Number, default: null },
    isShadowProbation: { type: Boolean, default: false },
    mentorVolunteerId: { type: String, default: null },
    telemetrySlaScore: { type: Number, default: null },
    aiBriefingGeneratedAt: { type: Date, default: null },
    peerEndorsement: {
      endorsedBy: { type: String, default: null },
      score: { type: Number, default: null },
      probationApproved: { type: Boolean, default: false },
      notes: { type: String, default: '' },
      submittedAt: { type: Date, default: null },
    },
    tocAudit: {
      auditedBy: { type: String, default: null },
      score: { type: Number, default: null },
      grade: { type: String, default: null },
      notes: { type: String, default: '' },
      auditedAt: { type: Date, default: null },
    },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

// Chống trùng dòng phản hồi cho cùng (incidentId, volunteerId)
VolunteerResponseSchema.index({ incidentId: 1, volunteerId: 1 }, { unique: true });

// Chống Race Condition double-book 1 Hiệp sĩ vào 2 ca cứu hộ đang chạy cùng lúc
VolunteerResponseSchema.index(
  { volunteerId: 1 },
  {
    unique: true,
    partialFilterExpression: {
      status: { $in: ['ACCEPTED', 'EN_ROUTE', 'ARRIVED', 'ON_SCENE'] },
    },
    name: 'unique_active_mission_per_hero',
  },
);

module.exports =
  mongoose.models.VolunteerResponse ||
  mongoose.model('VolunteerResponse', VolunteerResponseSchema);
