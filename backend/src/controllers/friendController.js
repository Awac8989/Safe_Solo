const friendService = require('../services/friendService');

function getIoFromReq(req) {
  try {
    return req.app.get('io') || require('../sockets/socketServer').getIo();
  } catch (_) {
    return null;
  }
}

class FriendController {
  async getMeCard(req, res, next) {
    try {
      const card = await friendService.getMeCard(req.user.id);
      console.log(`[Friends] me-card ok user=${req.user.id} safeId=${card.safeId}`);
      res.json({ success: true, data: card });
    } catch (error) {
      next(error);
    }
  }

  async lookup(req, res, next) {
    try {
      const q = String(req.query.q || '').trim();
      const io = getIoFromReq(req);
      const result = await friendService.lookupUser(req.user.id, q, io);
      console.log(`[Friends] lookup ok by=${req.user.id} q="${q}" -> found=${result.user?.safeId} (${result.relationStatus})`);
      res.json({ success: true, data: result });
    } catch (error) {
      console.log(`[Friends] lookup miss by=${req.user?.id} q="${req.query?.q}": ${error.message}`);
      next(error);
    }
  }

  async list(req, res, next) {
    try {
      const io = getIoFromReq(req);
      const data = await friendService.listFriendsAndRequests(req.user.id, io);
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async sendRequest(req, res, next) {
    try {
      const io = getIoFromReq(req);
      const data = await friendService.sendRequest(req.user.id, req.body || {}, io);
      res.status(201).json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async respond(req, res, next) {
    try {
      const io = getIoFromReq(req);
      const data = await friendService.respondToRequest(req.user.id, req.body || {}, io);
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async updateConnection(req, res, next) {
    try {
      const data = await friendService.updateConnection(
        req.user.id,
        req.params.connectionId,
        req.body || {},
      );
      res.json({ success: true, data: { connection: data } });
    } catch (error) {
      next(error);
    }
  }

  async removeConnection(req, res, next) {
    try {
      const io = getIoFromReq(req);
      const data = await friendService.removeConnection(req.user.id, req.params.connectionId, io);
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async blockUser(req, res, next) {
    try {
      const io = getIoFromReq(req);
      const targetUserId = String(req.body?.targetUserId || req.params?.targetUserId || '').trim();
      const data = await friendService.blockUser(req.user.id, targetUserId, io);
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async createEmergencyInvite(req, res, next) {
    try {
      const data = await friendService.createEmergencyInvite(req.user.id, req.body || {});
      res.status(201).json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async resolveEmergencyInvite(req, res, next) {
    try {
      const data = await friendService.resolveEmergencyInvite(req.params.code);
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async acceptEmergencyInvite(req, res, next) {
    try {
      const io = getIoFromReq(req);
      const data = await friendService.acceptEmergencyInvite(req.user.id, req.params.code, io);
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async unblockUser(req, res, next) {
    try {
      const targetUserId = String(req.body?.targetUserId || req.params?.targetUserId || '').trim();
      const data = await friendService.unblockUser(req.user.id, targetUserId);
      res.json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }
}

module.exports = new FriendController();
