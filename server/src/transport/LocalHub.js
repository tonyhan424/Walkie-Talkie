/**
 * Fan-out seam. LocalHub delivers to sockets connected to this process.
 * To run several relay instances, implement the same interface on top of
 * Redis pub/sub (publish -> PUBLISH room channel; each instance delivers locally).
 */
export class LocalHub {
  constructor() {
    /** @type {Map<string, Set<import('./Connection.js').Connection>>} */
    this.rooms = new Map();
  }

  attach(roomId, conn) {
    if (!this.rooms.has(roomId)) this.rooms.set(roomId, new Set());
    this.rooms.get(roomId).add(conn);
  }

  detach(roomId, conn) {
    const set = this.rooms.get(roomId);
    if (!set) return;
    set.delete(conn);
    if (set.size === 0) this.rooms.delete(roomId);
  }

  /** Number of live connections a user has in a room (a user may run several devices). */
  connectionCount(roomId, userId) {
    let n = 0;
    for (const c of this.rooms.get(roomId) ?? []) if (c.userId === userId) n += 1;
    return n;
  }

  roomSize(roomId) { return this.rooms.get(roomId)?.size ?? 0; }

  /**
   * @param {string} roomId
   * @param {object} frame
   * @param {{ exceptUserId?: string, onlyUserId?: string }} [opts]
   */
  publish(roomId, frame, opts = {}) {
    const json = JSON.stringify(frame);
    for (const c of this.rooms.get(roomId) ?? []) {
      if (opts.exceptUserId && c.userId === opts.exceptUserId) continue;
      if (opts.onlyUserId && c.userId !== opts.onlyUserId) continue;
      c.sendRaw(json);
    }
  }
}
