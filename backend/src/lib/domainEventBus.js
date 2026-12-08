const EventEmitter = require('events');

/**
 * Nhóm 64 (P2-A1): Domain Event Bus nhẹ giúp tháo các vòng import chéo
 * giữa authService <-> auth middleware, alertEventService <-> telegramBotService <-> watchRoutes.
 */
const DOMAIN_EVENTS = Object.freeze({
  SOS_TRIGGERED: 'domain:sos_triggered',
  WATCH_ALERT: 'domain:watch_alert',
  HERO_DISPATCHED: 'domain:hero_dispatched',
  GUARDIAN_ACK: 'domain:guardian_ack',
  COMMS_FAILED: 'domain:comms_failed',
  AUTH_SESSION_REVOKED: 'domain:auth_session_revoked',
});

const emitter = new EventEmitter();
emitter.setMaxListeners(50);

function onDomainEvent(eventName, handler) {
  if (!eventName || typeof handler !== 'function') return () => {};
  const safeHandler = (payload) => {
    try {
      const res = handler(payload);
      if (res && typeof res.catch === 'function') {
        res.catch((err) => {
          console.warn(`[DomainEventBus] Async listener error on ${eventName}:`, err?.message || err);
        });
      }
    } catch (err) {
      console.warn(`[DomainEventBus] Sync listener error on ${eventName}:`, err?.message || err);
    }
  };
  emitter.on(eventName, safeHandler);
  return () => emitter.off(eventName, safeHandler);
}

function emitDomainEvent(eventName, payload = {}) {
  if (!eventName) return false;
  return emitter.emit(eventName, {
    event: eventName,
    emittedAt: new Date().toISOString(),
    ...payload,
  });
}

module.exports = {
  DOMAIN_EVENTS,
  onDomainEvent,
  emitDomainEvent,
  _emitter: emitter,
};
