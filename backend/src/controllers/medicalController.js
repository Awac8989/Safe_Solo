const medicalService = require('../services/medicalService');

class MedicalController {
  // @desc    Create medical profile
  // @route   POST /api/medical
  // @access  Private
  async createMedicalProfile(req, res, next) {
    try {
      const profile = await medicalService.createMedicalProfile(req.user.id, req.body);

      res.status(201).json({
        success: true,
        data: profile
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Get medical profile
  // @route   GET /api/medical
  // @access  Private
  async getMedicalProfile(req, res, next) {
    try {
      const profile = await medicalService.getMedicalProfile(req.user.id);

      res.status(200).json({
        success: true,
        data: profile
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Update medical profile
  // @route   PUT /api/medical
  // @access  Private
  async updateMedicalProfile(req, res, next) {
    try {
      const profile = await medicalService.updateMedicalProfile(req.user.id, req.body);

      res.status(200).json({
        success: true,
        data: profile
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Delete medical profile
  // @route   DELETE /api/medical
  // @access  Private
  async deleteMedicalProfile(req, res, next) {
    try {
      const result = await medicalService.deleteMedicalProfile(req.user.id);

      res.status(200).json({
        success: true,
        data: result
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Get emergency medical profile (chỉ chính chủ, Người thân liên kết, Hiệp sĩ đang cứu ca active, hoặc Admin TOC)
  // @route   GET /api/medical/emergency/:userId
  // @access  Private (Authorized Responder / Guardian / Self / Admin)
  async getEmergencyProfile(req, res, next) {
    try {
      const { userId } = req.params;
      const requesterId = String(req.user?.id || '');
      const isSelf = requesterId === String(userId);
      const isAdmin = Boolean(req.adminUser || req.user?.role === 'admin');

      let authorized = isSelf || isAdmin;
      let accessReason = isSelf ? 'SELF' : (isAdmin ? 'ADMIN_TOC' : null);

      if (!authorized && requesterId) {
        const { resolveGuardiansForUser } = require('../services/guardianResolverService');
        const guardians = await resolveGuardiansForUser(userId).catch(() => []);
        if (guardians.some((g) => String(g.userId) === requesterId)) {
          authorized = true;
          accessReason = 'LINKED_GUARDIAN';
        }
      }

      if (!authorized && requesterId) {
        const RescueIncident = require('../models/RescueIncident');
        const activeIncident = await RescueIncident.findOne({
          victimId: String(userId),
          status: { $in: RescueIncident.ACTIVE_STATUSES },
          $or: [
            { assignedVolunteerId: requesterId },
            { backupVolunteerIds: requesterId },
          ],
        }).lean();
        if (activeIncident) {
          authorized = true;
          accessReason = 'ASSIGNED_HERO_ACTIVE_RESCUE';
        }
      }

      if (!authorized) {
        return res.status(403).json({
          success: false,
          error: 'Không có quyền xem hồ sơ y tế khẩn cấp của người dùng này (chỉ Người thân, Hiệp sĩ đang nhận ca SOS hoặc TOC 115)',
        });
      }

      const systemLogService = require('../services/systemLogService');
      await systemLogService.createLog({
        actionType: 'MEDICAL_EMERGENCY_PROFILE_ACCESSED',
        description: `Emergency medical profile of ${userId} accessed by ${requesterId} (${accessReason})`,
        metadata: { targetUserId: userId, requesterId, accessReason },
      }).catch(() => null);

      const profile = await medicalService.getEmergencyProfile(userId);

      res.status(200).json({
        success: true,
        data: profile
      });
    } catch (error) {
      next(error);
    }
  }
}

module.exports = new MedicalController();