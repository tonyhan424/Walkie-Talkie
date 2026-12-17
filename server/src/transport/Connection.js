import { newId } from '../ids.js';

/** Per-socket session context handed to every handler. */
export class Connection {
  constructor(socket, { now = () => Date.now() } = {}) {
    this.id = newId('conn');
    this.socket = socket;
    this.now = now;
    this.userId = null;
    this.displayName = null;
    this.roomId = null;
    this.lastSeenAt = now();
  }

  get inRoom() { return this.roomId !== null; }

  send(type, data = {}, requestId) {
    const frame = requestId ? { type, data, requestId } : { type, data };
    this.sendRaw(JSON.stringify(frame));
  }

  sendRaw(json) {
    if (this.socket.readyState === 1 /* OPEN */) this.socket.send(json);
  }
}
