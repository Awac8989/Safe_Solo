const safeTagService = require('../services/safeTagService');

class SafeTagController {
  async issueTag(req, res, next) {
    try {
      const { tagType, customCode } = req.body;
      const userId = req.adminUser ? (req.body.userId || req.user?.id) : req.user?.id;
      const tag = await safeTagService.issueSafeTag(userId, tagType, customCode);
      const nfcUrl = safeTagService.generateNfcCompactPayload(tag);
      res.status(201).json({ success: true, data: tag, nfcUrl });
    } catch (err) {
      next(err);
    }
  }

  async resolvePublic(req, res, next) {
    try {
      const { code } = req.params;
      const scanMetadata = {
        ip: req.ip,
        userAgent: req.get('user-agent'),
        location: (req.body && req.body.location) || null,
      };
      const result = await safeTagService.resolvePublicICEData(code, scanMetadata);
      const info = result.emergencyInfo || {};
      const rawAllergies = info.criticalAllergies ?? info.allergies;
      const allergies = Array.isArray(rawAllergies)
        ? (rawAllergies.length ? rawAllergies.join(', ') : 'Chưa ghi nhận')
        : (rawAllergies || 'Chưa ghi nhận');
      const conditions = Array.isArray(info.criticalConditions)
        ? (info.criticalConditions.length ? info.criticalConditions.join(', ') : 'Chưa ghi nhận')
        : (info.criticalConditions || 'Chưa ghi nhận');
      res.json({
        success: true,
        data: {
          ...result,
          tagUid: result.tagCode,
          fullName: info.displayName || info.fullName || 'Nạn nhân SafeSolo',
          bloodType: info.bloodType || 'Chưa cập nhật',
          allergiesSummary: allergies,
          emergencyContacts: info.emergencyContacts || [],
          dnrOrder: Boolean(info.dnrOrder),
          organDonor: Boolean(info.organDonor),
          chronicDiseasesMasked: conditions,
          tagStatus: result.status,
          complianceNote: result.guidanceNote,
        },
      });
    } catch (err) {
      next(err);
    }
  }

  async resolveMedical(req, res, next) {
    try {
      const { code } = req.params;
      const { incidentId } = req.body;
      // Dùng danh tính thật từ JWT thay vì tin req.body.doctorOrHeroUserId!
      const actorId = req.adminUser ? (req.body.doctorOrHeroUserId || req.user?.id) : req.user?.id;
      const result = await safeTagService.resolveMedicalTier2Data(code, actorId, incidentId);
      res.json({ success: true, data: result });
    } catch (err) {
      next(err);
    }
  }

  async requestOtp(req, res, next) {
    try {
      const { code } = req.params;
      const result = await safeTagService.requestTier2Otp(code);
      res.json({ success: true, data: result });
    } catch (err) {
      next(err);
    }
  }

  async verifyOtp(req, res, next) {
    try {
      const { code } = req.params;
      const { otp } = req.body;
      const metadata = { ip: req.ip, userAgent: req.get('user-agent') };
      const result = await safeTagService.verifyTier2Otp(code, otp, metadata);
      res.json({ success: true, data: result });
    } catch (err) {
      next(err);
    }
  }

  async emergencyBypass(req, res, next) {
    try {
      const { code } = req.params;
      const { paramedicLicense, emergencyIncidentId, clinicalJustification } = req.body || {};
      const resolvedParamedicId = req.adminUser ? String(req.adminUser.id) : (req.user?.id ? String(req.user.id) : '');
      const metadata = { ip: req.ip, userAgent: req.get('user-agent') };
      const result = await safeTagService.emergencyBypassTier2(code, {
        paramedicId: resolvedParamedicId,
        isAdminToc: Boolean(req.adminUser),
        paramedicLicense,
        emergencyIncidentId,
        clinicalJustification,
        clientMetadata: metadata,
      });
      res.json({ success: true, data: result });
    } catch (err) {
      next(err);
    }
  }

  async reportLost(req, res, next) {
    try {
      const { code } = req.params;
      const userId = req.adminUser ? (req.body.userId || req.user?.id) : req.user?.id;
      const result = await safeTagService.reportLostTag(code, userId);
      res.json({ success: true, data: result });
    } catch (err) {
      next(err);
    }
  }

  async reactivate(req, res, next) {
    try {
      const { code } = req.params;
      const userId = req.adminUser ? (req.body.userId || req.user?.id) : req.user?.id;
      const result = await safeTagService.reactivateTag(code, userId);
      res.json({ success: true, data: result });
    } catch (err) {
      next(err);
    }
  }

  async getOfflineCard(req, res, next) {
    try {
      const { code } = req.params;
      const result = await safeTagService.generateOfflineHtmlCard(code);
      res.type('html').send(result.htmlContent);
    } catch (err) {
      next(err);
    }
  }
}

module.exports = new SafeTagController();
