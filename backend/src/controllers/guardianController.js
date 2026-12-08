const guardianService = require('../services/guardianService');

class GuardianController {
  // @desc    Send guardian request
  // @route   POST /api/guardians/request
  // @access  Private
  async sendGuardianRequest(req, res, next) {
    try {
      const { guardianId, message } = req.body;
      const relationship = await guardianService.sendGuardianRequest(
        req.user.id,
        guardianId,
        message
      );

      res.status(201).json({
        success: true,
        data: relationship
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Respond to guardian request
  // @route   PUT /api/guardians/respond
  // @access  Private
  async respondToRequest(req, res, next) {
    try {
      const { relationshipId, action } = req.body;
      const relationship = await guardianService.respondToRequest(
        relationshipId,
        req.user.id,
        action
      );

      res.status(200).json({
        success: true,
        data: relationship
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Get user's guardians and proteges
  // @route   GET /api/guardians
  // @access  Private
  async getUserGuardians(req, res, next) {
    try {
      const relationships = await guardianService.getUserGuardians(req.user.id);

      res.status(200).json({
        success: true,
        data: relationships
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Get pending requests
  // @route   GET /api/guardians/requests
  // @access  Private
  async getPendingRequests(req, res, next) {
    try {
      const requests = await guardianService.getPendingRequests(req.user.id);

      res.status(200).json({
        success: true,
        data: requests
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Remove guardian relationship
  // @route   DELETE /api/guardians/:relationshipId
  // @access  Private
  async removeRelationship(req, res, next) {
    try {
      const { relationshipId } = req.params;
      const result = await guardianService.removeRelationship(relationshipId, req.user.id);

      res.status(200).json({
        success: true,
        data: result
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Block user
  // @route   PUT /api/guardians/:relationshipId/block
  // @access  Private
  async blockUser(req, res, next) {
    try {
      const { relationshipId } = req.params;
      const result = await guardianService.blockUser(relationshipId, req.user.id);

      res.status(200).json({
        success: true,
        data: result
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Search users
  // @route   GET /api/guardians/search
  // @access  Private
  async searchUsers(req, res, next) {
    try {
      const { q: query, limit } = req.query;

      if (!query || query.trim().length < 2) {
        return res.status(400).json({
          success: false,
          error: 'Search query must be at least 2 characters long'
        });
      }

      const users = await guardianService.searchUsers(
        query.trim(),
        req.user.id,
        parseInt(limit) || 20
      );

      res.status(200).json({
        success: true,
        data: users
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Get Omnichannel alert status and configured channels
  // @route   GET /api/guardians/omnichannel/status
  // @access  Private
  async getOmnichannelStatus(req, res, next) {
    try {
      const data = await guardianService.getOmnichannelStatus(req.user.id);
      res.status(200).json({
        success: true,
        data,
      });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Broadcast emergency alert across Telegram, Zalo ZNS, SMS, and Voice Call
  // @route   POST /api/guardians/alert/broadcast
  // @access  Private
  async broadcastOmnichannelAlert(req, res, next) {
    try {
      const result = await guardianService.broadcastOmnichannelAlert(req.user.id, req.body);
      res.status(200).json({
        success: true,
        data: result,
      });
    } catch (error) {
      next(error);
    }
  }

  async _isAuthorizedForSeniorTarget(req, targetUserId) {
    if (req.adminUser) return true;
    const callerId = String(req.user?.id || '').trim();
    const targetId = String(targetUserId || '').trim();
    if (!callerId || !targetId) return false;
    if (callerId === targetId) return true;
    const { resolveGuardiansForUser } = require('../services/guardianResolverService');
    const guardians = await resolveGuardiansForUser(targetId).catch(() => []);
    return (guardians || []).some((g) => String(g.userId || '') === callerId);
  }

  // @desc    Check Dementia Wandering Safe Zone Geofence
  // @route   POST /api/guardians/senior/dementia-check
  // @access  Private
  async checkDementiaGeofence(req, res, next) {
    try {
      const userId = String(req.body?.userId || req.user.id).trim();
      const allowed = await this._isAuthorizedForSeniorTarget(req, userId);
      if (!allowed) {
        return res.status(403).json({
          success: false,
          code: 'FORBIDDEN_GUARDIAN_SCOPE',
          error: 'Bạn chưa phải Người bảo hộ được xác thực của người dùng này.',
        });
      }
      const { lat, lng } = req.body;
      const result = await guardianService.checkDementiaGeofence(userId, lat, lng);
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Record Critical Life-Support Medication intake
  // @route   POST /api/guardians/senior/medication-confirm
  // @access  Private
  async recordCriticalMedication(req, res, next) {
    try {
      const userId = String(req.body?.userId || req.user.id).trim();
      const allowed = await this._isAuthorizedForSeniorTarget(req, userId);
      if (!allowed) {
        return res.status(403).json({
          success: false,
          code: 'FORBIDDEN_GUARDIAN_SCOPE',
          error: 'Bạn chưa phải Người bảo hộ được xác thực của người dùng này.',
        });
      }
      const { medicationName } = req.body;
      const result = await guardianService.recordCriticalMedicationIntake(userId, medicationName);
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  // @desc    Calculate Family Peace of Mind Index (0-100%)
  // @route   GET /api/guardians/senior/peace-of-mind/:userId
  // @access  Private
  async getPeaceOfMindIndex(req, res, next) {
    try {
      const userId = String(req.params?.userId || req.user.id).trim();
      const allowed = await this._isAuthorizedForSeniorTarget(req, userId);
      if (!allowed) {
        return res.status(403).json({
          success: false,
          code: 'FORBIDDEN_GUARDIAN_SCOPE',
          error: 'Bạn chưa phải Người bảo hộ được xác thực của người dùng này.',
        });
      }
      const result = await guardianService.calculateGuardianPeaceOfMindIndex(userId);
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async createInviteLink(req, res, next) {
    try {
      const result = await guardianService.createGuardianInviteLink(req.user.id, req.body || {});
      res.status(201).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async getPublicInvite(req, res, next) {
    try {
      const result = await guardianService.getPublicGuardianInvite(req.params.inviteCode);
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async acceptPublicInvite(req, res, next) {
    try {
      const result = await guardianService.acceptPublicGuardianInvite(req.params.inviteCode, req.body || {});
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async sendSoftPulse(req, res, next) {
    try {
      const result = await guardianService.sendSoftPulse(req.user.id, req.body || {});
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/guardians/welfare-confirm/:targetUserId
   * Người bảo hộ xác nhận đã gọi/liên hệ thấy người thân an toàn -> đưa về SAFE & dời sang mốc kế tiếp.
   */
  async confirmWelfareSafe(req, res, next) {
    try {
      const User = require('../models/User');
      const CheckInHistory = require('../models/CheckInHistory');
      const { createAlertEvent } = require('../services/alertEventService');
      const { applyActiveProofToUserDoc } = require('../services/checkinPolicyService');
      const { resolveGuardiansForUser } = require('../services/guardianResolverService');
      const { getIo } = require('../sockets/socketServer');
      const { toIso } = require('../lib/mongoCore');

      const guardianId = String(req.user.id);
      const targetUserId = String(req.params.targetUserId || '').trim();
      const note = String(req.body?.note || 'Người thân đã gọi xác nhận an toàn').trim();

      const [guardianDoc, targetDoc] = await Promise.all([
        User.findById(guardianId).lean(),
        User.findById(targetUserId),
      ]);
      if (!targetDoc) {
        return res.status(404).json({ success: false, error: 'Không tìm thấy tài khoản người thân.' });
      }

      const guardians = await resolveGuardiansForUser(targetUserId);
      const isAuthorized =
        guardianId === targetUserId ||
        (guardians || []).some((g) => String(g.userId) === guardianId);
      if (!isAuthorized) {
        return res.status(403).json({
          success: false,
          error: 'Bạn chưa nằm trong danh sách Người bảo hộ của tài khoản này.',
        });
      }

      const now = new Date();
      const guardianName = guardianDoc?.fullName || 'Người bảo hộ';
      const nextDeadline = applyActiveProofToUserDoc(targetDoc, now, guardianName);
      await targetDoc.save();

      await CheckInHistory.create({
        userId: targetUserId,
        checkinTime: now,
        type: 'GUARDIAN_VERIFIED_SAFE',
        note: `${guardianName}: ${note}`,
      }).catch(() => {});

      await createAlertEvent({
        userId: targetUserId,
        level: 'INFO',
        status: 'GUARDIAN_WELFARE_CONFIRMED',
        source: 'GUARDIAN',
        title: 'Người thân xác nhận an toàn',
        message: `${guardianName} đã liên hệ và xác nhận ${targetDoc.fullName} an toàn. Đã dời sang mốc kế tiếp.`,
        metadata: { guardianId, guardianName, note, nextDeadline: toIso(nextDeadline) },
      }).catch(() => {});

      try {
        const io = getIo();
        const payload = {
          targetUserId,
          guardianId,
          guardianName,
          note,
          nextDeadline: toIso(nextDeadline),
          resolvedAt: toIso(now),
        };
        io.to(`user:${targetUserId}`).emit('GUARDIAN_WELFARE_RESOLVED', payload);
        io.to('admin_toc').emit('GUARDIAN_WELFARE_RESOLVED', payload);
      } catch (_) {}

      return res.status(200).json({
        success: true,
        data: {
          targetUserId,
          fullName: targetDoc.fullName,
          confirmedBy: guardianName,
          currentStatus: 'SAFE',
          checkinStage: 'SAFE',
          nextDeadline: toIso(nextDeadline),
        },
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/guardians/welfare-escalate/:targetUserId
   * Người bảo hộ báo KHÔNG liên lạc được -> nâng cấp thành sự cố SOS thật đẩy ngay lên TOC.
   */
  async escalateWelfareSos(req, res, next) {
    try {
      const User = require('../models/User');
      const { triggerSosForUser } = require('../services/sosService');
      const { resolveGuardiansForUser } = require('../services/guardianResolverService');
      const { getIo } = require('../sockets/socketServer');
      const { mapUserDoc } = require('../lib/mongoCore');

      const guardianId = String(req.user.id);
      const targetUserId = String(req.params.targetUserId || '').trim();
      const note = String(req.body?.note || 'Người thân gọi nhiều lần không liên lạc được').trim();

      const [guardianDoc, targetDoc] = await Promise.all([
        User.findById(guardianId).lean(),
        User.findById(targetUserId),
      ]);
      if (!targetDoc) {
        return res.status(404).json({ success: false, error: 'Không tìm thấy tài khoản người thân.' });
      }

      const guardians = await resolveGuardiansForUser(targetUserId);
      const isAuthorized =
        guardianId === targetUserId ||
        (guardians || []).some((g) => String(g.userId) === guardianId);
      if (!isAuthorized) {
        return res.status(403).json({
          success: false,
          error: 'Bạn chưa nằm trong danh sách Người bảo hộ của tài khoản này.',
        });
      }

      targetDoc.checkinStage = 'ESCALATED_SOS';
      await targetDoc.save();

      let io = null;
      try {
        io = getIo();
      } catch (_) {}

      const sosResult = await triggerSosForUser(io, mapUserDoc(targetDoc), {
        incidentType: 'GUARDIAN_UNRESPONSIVE_ESCALATION',
        triggerSource: 'GUARDIAN_WELFARE_ESCALATE',
        source: 'GUARDIAN_APP',
        notes: `${guardianDoc?.fullName || 'Người bảo hộ'}: ${note}`,
      });

      return res.status(201).json({
        success: true,
        data: {
          targetUserId,
          escalatedBy: guardianDoc?.fullName || 'Người bảo hộ',
          emergencyLogId: sosResult?.emergencyLog?._id || null,
          checkinStage: 'ESCALATED_SOS',
        },
      });
    } catch (error) {
      next(error);
    }
  }
}

module.exports = new GuardianController();