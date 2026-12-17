/**
 * RoomRepository — the storage seam for all room-scoped state.
 *
 * Every method is async so the in-memory v1 store can be swapped for Redis
 * or Postgres without touching the event handlers. Implementations must
 * return plain JSON-serialisable objects (copies, never live references).
 *
 * @typedef {{ roomId: string, roomCode: string, createdAt: number }} Room
 * @typedef {{ userId: string, displayName: string, presence: 'active'|'idle',
 *             lastActiveAt: number, joinedAt: number }} Member
 * @typedef {{ id: string, roomId: string, kind: string, senderId: string,
 *             senderName: string, text: string, mentions: string[], sentAt: number }} Message
 * @typedef {{ message: Message, expectedUserIds: string[], confirmedUserIds: string[],
 *             createdAt: number, expiresAt: number }} Confirmation
 * @typedef {{ id: string, senderId: string, senderName: string, text: string, sentAt: number }} ThreadReply
 * @typedef {{ id: string, roomId: string, root: Message, replies: ThreadReply[],
 *             createdAt: number, createdBy: string }} Thread
 *
 * @interface
 */
export class RoomRepository {
  /** @returns {Promise<Room>} */ async createRoom(_room) { throw notImplemented(); }
  /** @returns {Promise<Room|null>} */ async getRoom(_roomId) { throw notImplemented(); }
  /** @returns {Promise<Room|null>} */ async getRoomByCode(_roomCode) { throw notImplemented(); }
  /** Deletes the room and everything scoped to it. */ async deleteRoom(_roomId) { throw notImplemented(); }

  /** @returns {Promise<Member>} */ async upsertMember(_roomId, _member) { throw notImplemented(); }
  /** @returns {Promise<Member|null>} */ async getMember(_roomId, _userId) { throw notImplemented(); }
  /** @returns {Promise<Member|null>} */ async updateMember(_roomId, _userId, _patch) { throw notImplemented(); }
  async removeMember(_roomId, _userId) { throw notImplemented(); }
  /** @returns {Promise<Member[]>} */ async listMembers(_roomId) { throw notImplemented(); }

  /** Short-lived buffer so a normal message can be promoted to a thread. Never persisted. */
  async putRecentMessage(_roomId, _message, _ttlMs) { throw notImplemented(); }
  /** @returns {Promise<Message|null>} */ async getRecentMessage(_roomId, _messageId) { throw notImplemented(); }

  async putConfirmation(_roomId, _confirmation) { throw notImplemented(); }
  /** @returns {Promise<Confirmation|null>} */ async getConfirmation(_roomId, _messageId) { throw notImplemented(); }
  async deleteConfirmation(_roomId, _messageId) { throw notImplemented(); }
  /** @returns {Promise<Confirmation[]>} */ async listConfirmations(_roomId) { throw notImplemented(); }

  async putThread(_roomId, _thread) { throw notImplemented(); }
  /** @returns {Promise<Thread|null>} */ async getThread(_roomId, _threadId) { throw notImplemented(); }
  /** @returns {Promise<Thread|null>} */ async findThreadByRootMessage(_roomId, _messageId) { throw notImplemented(); }
  /** @returns {Promise<boolean>} true if something was deleted */ async deleteThread(_roomId, _threadId) { throw notImplemented(); }
  /** @returns {Promise<Thread[]>} */ async listThreads(_roomId) { throw notImplemented(); }

  /** @returns {Promise<number>} epoch ms, 0 if none */ async getCooldownUntil(_roomId, _userId) { throw notImplemented(); }
  async setCooldownUntil(_roomId, _userId, _until) { throw notImplemented(); }
}

function notImplemented() {
  return new Error('RoomRepository method not implemented');
}
