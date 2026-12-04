const jwt = require('jsonwebtoken');

const JWT_SECRET = process.env.JWT_SECRET || 'safesolo-dev-secret';
const VALID_ROLES = new Set(['superadmin', 'dispatcher', 'moderator']);
const CLAIM_TTL_MS = 15 * 60 * 1000;

let sharedIo = null;
// socketId -> { socketId, id, name, email, role, roleTitle, badgeNumber, currentPath, connectedAt }
const onlineOperators = new Map();
// caseKey (`INCIDENT:<id>` | `KYC:<id>` | `DECISION:<id>`) -> claim object
const activeCaseClaims = new Map();

function pruneExpiredClaims(nowMs = Date.now()) {
  let pruned = false;
  for (const [key, claim] of activeCaseClaims.entries()) {
    if (claim.expiresAt <= nowMs) {
      activeCaseClaims.delete(key);
      pruned = true;
    }
  }
  return pruned;
}

function getOnlineOperators() {
  return Array.from(onlineOperators.values());
}

function getActiveCaseClaims() {
  pruneExpiredClaims();
  return Array.from(activeCaseClaims.values());
}

function claimCaseInternal({ entityType, entityId, operator, forceTakeover = false, nowMs = Date.now() }) {
  pruneExpiredClaims(nowMs);
  const caseKey = `${String(entityType || 'INCIDENT').toUpperCase()}:${String(entityId)}`;
  const existing = activeCaseClaims.get(caseKey);

  if (existing && existing.operatorId !== operator.id) {
    if (!forceTakeover || operator.role !== 'superadmin') {
      return {
        ok: false,
        reason: 'ALREADY_CLAIMED_BY_OTHER_OPERATOR',
        claimedBy: existing,
      };
    }
  }

  const claim = {
    caseKey,
    entityType: String(entityType || 'INCIDENT').toUpperCase(),
    entityId: String(entityId),
    operatorId: operator.id,
    operatorName: operator.name,
    operatorRole: operator.role,
    badgeNumber: operator.badgeNumber || 'TOC',
    socketId: operator.socketId || null,
    claimedAt: new Date(nowMs).toISOString(),
    expiresAt: nowMs + CLAIM_TTL_MS,
  };
  activeCaseClaims.set(caseKey, claim);
  return { ok: true, claim };
}

function releaseCaseInternal({ entityType, entityId, operatorId, isSuperAdmin = false }) {
  const caseKey = `${String(entityType || 'INCIDENT').toUpperCase()}:${String(entityId)}`;
  const existing = activeCaseClaims.get(caseKey);
  if (!existing) return { ok: true, released: false };
  if (existing.operatorId !== operatorId && !isSuperAdmin) {
    return { ok: false, reason: 'NOT_CLAIM_OWNER' };
  }
  activeCaseClaims.delete(caseKey);
  return { ok: true, released: true, caseKey };
}

function releaseAllClaimsBySocket(socketId) {
  let changed = false;
  for (const [key, claim] of activeCaseClaims.entries()) {
    if (claim.socketId === socketId) {
      activeCaseClaims.delete(key);
      changed = true;
    }
  }
  return changed;
}

function broadcastPresenceAndClaims() {
  if (!sharedIo) return;
  sharedIo.to('admin_toc').emit('toc:operators_online', {
    operators: getOnlineOperators(),
    ts: new Date().toISOString(),
  });
  sharedIo.to('admin_toc').emit('toc:case_claims_updated', {
    claims: getActiveCaseClaims(),
    ts: new Date().toISOString(),
  });
}

function emitTocEvent(eventType, payload = {}) {
  if (!sharedIo) return;
  sharedIo.to('admin_toc').emit('toc:live_event', {
    eventType,
    payload,
    ts: new Date().toISOString(),
  });
}

function initializeTocSocket(io) {
  sharedIo = io;

  io.on('connection', (socket) => {
    const rawToken =
      socket.handshake?.auth?.adminToken ||
      socket.handshake?.auth?.token ||
      socket.handshake?.query?.adminToken;

    if (!rawToken) return;

    let decoded = null;
    try {
      decoded = jwt.verify(String(rawToken), JWT_SECRET);
    } catch (_err) {
      return;
    }

    if (!decoded || decoded.tokenType !== 'admin_toc' || !VALID_ROLES.has(decoded.role)) {
      return;
    }

    const operator = {
      socketId: socket.id,
      id: decoded.id,
      name: decoded.name || 'Điều phối viên TOC',
      email: decoded.email || '',
      role: decoded.role,
      roleTitle: decoded.roleTitle || '',
      badgeNumber: decoded.badgeNumber || 'TOC',
      currentPath: '/',
      connectedAt: new Date().toISOString(),
    };

    socket.join('admin_toc');
    onlineOperators.set(socket.id, operator);
    broadcastPresenceAndClaims();

    socket.on('toc:ping', (cb) => {
      if (typeof cb === 'function') {
        cb({ ok: true, serverTs: Date.now() });
      }
    });

    socket.on('toc:update_path', ({ path } = {}) => {
      const op = onlineOperators.get(socket.id);
      if (op && typeof path === 'string') {
        op.currentPath = path.slice(0, 80);
        broadcastPresenceAndClaims();
      }
    });

    socket.on('toc:claim_case', ({ entityType, entityId, forceTakeover } = {}, cb) => {
      const res = claimCaseInternal({
        entityType,
        entityId,
        operator,
        forceTakeover: Boolean(forceTakeover),
      });
      if (res.ok) {
        broadcastPresenceAndClaims();
      }
      if (typeof cb === 'function') cb(res);
    });

    socket.on('toc:release_case', ({ entityType, entityId } = {}, cb) => {
      const res = releaseCaseInternal({
        entityType,
        entityId,
        operatorId: operator.id,
        isSuperAdmin: operator.role === 'superadmin',
      });
      if (res.ok && res.released) {
        broadcastPresenceAndClaims();
      }
      if (typeof cb === 'function') cb(res);
    });

    socket.on('disconnect', () => {
      onlineOperators.delete(socket.id);
      releaseAllClaimsBySocket(socket.id);
      broadcastPresenceAndClaims();
    });
  });
}

function resetTocSocketStateForTests() {
  onlineOperators.clear();
  activeCaseClaims.clear();
}

module.exports = {
  initializeTocSocket,
  emitTocEvent,
  getOnlineOperators,
  getActiveCaseClaims,
  claimCaseInternal,
  releaseCaseInternal,
  releaseAllClaimsBySocket,
  resetTocSocketStateForTests,
};
