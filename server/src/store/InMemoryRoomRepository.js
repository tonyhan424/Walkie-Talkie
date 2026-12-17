import { RoomRepository } from './RoomRepository.js';

const clone = (v) => (v === null || v === undefined ? null : structuredClone(v));

/**
 * v1 store: everything lives in process memory. Restarting the relay clears
 * all rooms, which is acceptable for an ephemeral walkie-talkie.
 */
export class InMemoryRoomRepository extends RoomRepository {
  constructor({ now = () => Date.now() } = {}) {
    super();
    this.now = now;
    /** @type {Map<string, RoomState>} */
    this.rooms = new Map();
    /** @type {Map<string, string>} roomCode -> roomId */
    this.codes = new Map();
  }

  #state(roomId) {
    const s = this.rooms.get(roomId);
    if (!s) throw new Error(`Unknown room ${roomId}`);
    return s;
  }

  async createRoom(room) {
    if (this.codes.has(room.roomCode)) throw new Error('Room code collision');
    this.rooms.set(room.roomId, {
      room: { ...room },
      members: new Map(),
      recent: new Map(),
      confirmations: new Map(),
      threads: new Map(),
      cooldowns: new Map(),
    });
    this.codes.set(room.roomCode, room.roomId);
    return clone(room);
  }

  async getRoom(roomId) { return clone(this.rooms.get(roomId)?.room); }

  async getRoomByCode(roomCode) {
    const id = this.codes.get(roomCode);
    return id ? this.getRoom(id) : null;
  }

  async deleteRoom(roomId) {
    const s = this.rooms.get(roomId);
    if (!s) return;
    this.codes.delete(s.room.roomCode);
    this.rooms.delete(roomId);
  }

  async upsertMember(roomId, member) {
    this.#state(roomId).members.set(member.userId, { ...member });
    return clone(member);
  }

  async getMember(roomId, userId) { return clone(this.rooms.get(roomId)?.members.get(userId)); }

  async updateMember(roomId, userId, patch) {
    const members = this.#state(roomId).members;
    const current = members.get(userId);
    if (!current) return null;
    const next = { ...current, ...patch };
    members.set(userId, next);
    return clone(next);
  }

  async removeMember(roomId, userId) { this.rooms.get(roomId)?.members.delete(userId); }

  async listMembers(roomId) { return [...(this.rooms.get(roomId)?.members.values() ?? [])].map(clone); }

  async putRecentMessage(roomId, message, ttlMs) {
    const recent = this.#state(roomId).recent;
    recent.set(message.id, { message: { ...message }, expiresAt: this.now() + ttlMs });
    this.#sweepRecent(recent);
  }

  async getRecentMessage(roomId, messageId) {
    const entry = this.rooms.get(roomId)?.recent.get(messageId);
    if (!entry) return null;
    if (entry.expiresAt <= this.now()) {
      this.rooms.get(roomId).recent.delete(messageId);
      return null;
    }
    return clone(entry.message);
  }

  #sweepRecent(recent) {
    const t = this.now();
    for (const [id, entry] of recent) if (entry.expiresAt <= t) recent.delete(id);
  }

  async putConfirmation(roomId, c) { this.#state(roomId).confirmations.set(c.message.id, clone(c)); }

  async getConfirmation(roomId, messageId) {
    const c = this.rooms.get(roomId)?.confirmations.get(messageId);
    if (!c) return null;
    if (c.expiresAt <= this.now()) {
      this.rooms.get(roomId).confirmations.delete(messageId);
      return null;
    }
    return clone(c);
  }

  async deleteConfirmation(roomId, messageId) { this.rooms.get(roomId)?.confirmations.delete(messageId); }

  async listConfirmations(roomId) {
    const s = this.rooms.get(roomId);
    if (!s) return [];
    const t = this.now();
    for (const [id, c] of s.confirmations) if (c.expiresAt <= t) s.confirmations.delete(id);
    return [...s.confirmations.values()].map(clone).sort((a, b) => a.createdAt - b.createdAt);
  }

  async putThread(roomId, thread) { this.#state(roomId).threads.set(thread.id, clone(thread)); }

  async getThread(roomId, threadId) { return clone(this.rooms.get(roomId)?.threads.get(threadId)); }

  async findThreadByRootMessage(roomId, messageId) {
    for (const t of this.rooms.get(roomId)?.threads.values() ?? []) if (t.root.id === messageId) return clone(t);
    return null;
  }

  async deleteThread(roomId, threadId) { return this.rooms.get(roomId)?.threads.delete(threadId) ?? false; }

  async listThreads(roomId) {
    return [...(this.rooms.get(roomId)?.threads.values() ?? [])].map(clone).sort((a, b) => a.createdAt - b.createdAt);
  }

  async getCooldownUntil(roomId, userId) { return this.rooms.get(roomId)?.cooldowns.get(userId) ?? 0; }

  async setCooldownUntil(roomId, userId, until) { this.#state(roomId).cooldowns.set(userId, until); }
}

/**
 * @typedef {object} RoomState
 * @property {import('./RoomRepository.js').Room} room
 * @property {Map<string, object>} members
 * @property {Map<string, {message: object, expiresAt: number}>} recent
 * @property {Map<string, object>} confirmations
 * @property {Map<string, object>} threads
 * @property {Map<string, number>} cooldowns
 */
