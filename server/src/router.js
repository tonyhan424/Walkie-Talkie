import { ErrorCodes, ProtocolError, ServerEvents } from './protocol.js';

/**
 * Minimal event router: one async handler per event type.
 * Handlers receive (conn, data, frame) and may throw ProtocolError.
 */
export class EventRouter {
  constructor({ logger = console } = {}) {
    this.handlers = new Map();
    this.logger = logger;
  }

  on(type, handler) {
    if (this.handlers.has(type)) throw new Error(`Duplicate handler for ${type}`);
    this.handlers.set(type, handler);
    return this;
  }

  async dispatch(conn, raw) {
    let frame;
    try {
      frame = JSON.parse(raw);
    } catch {
      conn.send(ServerEvents.ERROR, { code: ErrorCodes.BAD_REQUEST, message: 'Invalid JSON' });
      return;
    }
    const requestId = typeof frame?.requestId === 'string' ? frame.requestId.slice(0, 64) : undefined;
    const handler = this.handlers.get(frame?.type);
    if (!handler) {
      conn.send(ServerEvents.ERROR, { code: ErrorCodes.UNKNOWN_EVENT, message: `Unknown event "${frame?.type}"` }, requestId);
      return;
    }
    const data = frame.data && typeof frame.data === 'object' ? frame.data : {};
    try {
      await handler(conn, data, { type: frame.type, requestId });
    } catch (err) {
      if (err instanceof ProtocolError) {
        conn.send(ServerEvents.ERROR, { code: err.code, message: err.message, event: frame.type, ...err.extra }, requestId);
      } else {
        this.logger.error(`[router] ${frame.type} failed`, err);
        conn.send(ServerEvents.ERROR, { code: 'internal', message: 'Internal error', event: frame.type }, requestId);
      }
    }
  }
}
