const vitalityService = require('../services/vitalityService');

function getIo(req) {
  try {
    return req.app.get('io') || require('../sockets/socketServer').getIo();
  } catch (_) {
    return null;
  }
}

class VitalityController {
  async getDashboard(req, res, next) {
    try {
      const data = await vitalityService.getVitalityDashboard(req.user.id);
      return res.json({ success: true, data });
    } catch (err) {
      return next(err);
    }
  }

  async updateHydration(req, res, next) {
    try {
      const data = await vitalityService.updateHydration(req.user.id, req.body || {});
      return res.json({ success: true, data });
    } catch (err) {
      return next(err);
    }
  }

  async logSleep(req, res, next) {
    try {
      const data = await vitalityService.logSleepFeedback(req.user.id, req.body || {});
      return res.json({ success: true, data });
    } catch (err) {
      return next(err);
    }
  }

  async listWorkouts(req, res, next) {
    try {
      const workouts = await vitalityService.listWorkouts(req.user.id, {
        limit: Number(req.query.limit || 20),
      });
      return res.json({ success: true, data: { workouts } });
    } catch (err) {
      return next(err);
    }
  }

  async recordWorkout(req, res, next) {
    try {
      const data = await vitalityService.recordWorkoutSession(
        req.user.id,
        req.body || {},
        getIo(req),
      );
      return res.status(201).json({ success: true, data });
    } catch (err) {
      return next(err);
    }
  }

  async getLeaderboard(req, res, next) {
    try {
      const data = await vitalityService.getWeeklyLeaderboard(req.user.id, {
        scope: req.query.scope || 'FRIENDS',
        metric: req.query.metric || 'STEPS',
      });
      return res.json({ success: true, data });
    } catch (err) {
      return next(err);
    }
  }

  async listChallenges(req, res, next) {
    try {
      const challenges = await vitalityService.listChallenges(req.user.id, {
        scope: req.query.scope || 'ALL',
      });
      return res.json({ success: true, data: { challenges } });
    } catch (err) {
      return next(err);
    }
  }

  async createChallenge(req, res, next) {
    try {
      const challenge = await vitalityService.createChallenge(
        req.user.id,
        req.body || {},
        getIo(req),
      );
      return res.status(201).json({ success: true, data: { challenge } });
    } catch (err) {
      return next(err);
    }
  }

  async joinChallenge(req, res, next) {
    try {
      const challenge = await vitalityService.joinChallenge(
        req.user.id,
        req.params.challengeId,
        getIo(req),
      );
      return res.json({ success: true, data: { challenge } });
    } catch (err) {
      return next(err);
    }
  }

  async cheerParticipant(req, res, next) {
    try {
      const data = await vitalityService.cheerParticipant(
        req.user.id,
        req.params.challengeId,
        req.body?.targetUserId,
        getIo(req),
      );
      return res.json({ success: true, data });
    } catch (err) {
      return next(err);
    }
  }
}

module.exports = new VitalityController();
