import { EventRouter } from './router.js';
import {
  ClientEvents, ServerEvents, MessageKinds, ErrorCodes, ProtocolError,
  sanitizeText, charCount, isOptionalString,
} from './protocol.js';
import { newId, newRoomCode, normalizeRoomCode } from './ids.js';

const publicMember = (m) => ({
  userId: m.userId,
  displayName: m.displayName,
  presence: m.presence,
  lastActiveAt: m.lastActiveAt,
});

/**
 * Wires handlers for every client event onto an EventRouter.
 * All state goes through `repo`; all fan-out goes through `hub`.
 */
export function createRelay({ repo, hub, auth, config, now = () => Date.now(), logger = console }) {
  const router = new EventRouter({ logger });
  /** roomId -> timeout handle for deleting empty rooms */
  const emptyRoomTimers = new Map();
  /** threadId -> timeout handle for clearing quiet threads */
  const threadTimers = new Map();
  /** threadId -> thread that just cleared; a reply already being typed brings it back */
  const clearedThreads = new Map();

  // ---------- helpers ----------

  const requireRoom = (conn) => {
    if (!conn.inRoom) throw new ProtocolError(ErrorCodes.NOT_IN_ROOM, 'Join a room first');
    return conn.roomId;
  };

  const validateText = (raw) => {
    const text = sanitizeText(raw);
    if (!text) throw new ProtocolError(ErrorCodes.EMPTY, 'Message is empty');
    const len = charCount(text);
    if (len > config.maxMessageChars) {
      throw new ProtocolError(ErrorCodes.TOO_LONG, `Messages are limited to ${config.maxMessageChars} characters`, {
        maxMessageChars: config.maxMessageChars,
      });
    }
    return text;
  };

  const markActive = async (roomId, userId) => {
    const t = now();
    const m = await repo.updateMember(roomId, userId, { presence: 'active', lastActiveAt: t });
    return m;
  };

  const sanitizeMentions = async (roomId, mentions, senderId) => {
    if (!Array.isArray(mentions)) return [];
    const members = new Set((await repo.listMembers(roomId)).map((m) => m.userId));
    return [...new Set(mentions.filter((id) => typeof id === 'string' && id !== senderId && members.has(id)))].slice(0, 20);
  };

  const cancelEmptyRoomTimer = (roomId) => {
    const timer = emptyRoomTimers.get(roomId);
    if (timer) clearTimeout(timer);
    emptyRoomTimers.delete(roomId);
  };

  const scheduleEmptyRoomCleanup = (roomId) => {
    cancelEmptyRoomTimer(roomId);
    const timer = setTimeout(async () => {
      emptyRoomTimers.delete(roomId);
      if (hub.roomSize(roomId) === 0) {
        await repo.deleteRoom(roomId);
        logger.info?.(`[relay] discarded empty room ${roomId}`);
      }
    }, config.emptyRoomTtlMs);
    timer.unref?.();
    emptyRoomTimers.set(roomId, timer);
  };

  const setThreadTimer = (threadId, ms, onFire) => {
    clearTimeout(threadTimers.get(threadId));
    const timer = setTimeout(() => {
      threadTimers.delete(threadId);
      Promise.resolve(onFire()).catch((err) => logger.error?.('[relay] clearing a thread failed', err));
    }, ms);
    timer.unref?.();
    threadTimers.set(threadId, timer);
  };

  /** (Re)start the countdown that clears a thread from everyone's History. */
  const scheduleThreadClear = (roomId, threadId) => {
    setThreadTimer(threadId, config.threadTtlMs, async () => {
      const thread = await repo.getThread(roomId, threadId);
      if (!thread) return;
      const isPending = (await repo.listConfirmations(roomId))
        .some(({ message }) => message.threadId === threadId || message.id === thread.root.id);
      if (isPending) return scheduleThreadClear(roomId, threadId);
      await repo.deleteThread(roomId, threadId);
      clearedThreads.set(threadId, thread);
      setThreadTimer(threadId, config.replyWindowMs, () => clearedThreads.delete(threadId));
      // Nobody closed it, so there is no "deleted thread" note and closedBy is empty.
      hub.publish(roomId, { type: ServerEvents.THREAD_CLOSED, data: { threadId, closedBy: '' } });
    });
  };

  const createUniqueRoom = async () => {
    for (let attempt = 0; attempt < 20; attempt += 1) {
      const roomCode = newRoomCode(config.roomCodeLength, config.roomCodeAlphabet);
      if (await repo.getRoomByCode(roomCode)) continue;
      return repo.createRoom({ roomId: newId('room'), roomCode, createdAt: now() });
    }
    throw new Error('Could not allocate a room code');
  };

  /** Detach a connection from its room. `explicit` = user chose to leave (vs. socket drop). */
  const detach = async (conn, { explicit }) => {
    const roomId = conn.roomId;
    if (!roomId) return;
    hub.detach(roomId, conn);
    conn.roomId = null;
    if (hub.connectionCount(roomId, conn.userId) === 0) {
      await repo.removeMember(roomId, conn.userId);
      hub.publish(roomId, { type: ServerEvents.MEMBER_LEFT, data: { userId: conn.userId } });
      if (explicit) await dropFromPendingConfirmations(roomId, conn.userId);
    }
    if (hub.roomSize(roomId) === 0) scheduleEmptyRoomCleanup(roomId);
  };

  const resolveIfComplete = async (roomId, c) => {
    const expected = c.expectedUserIds;
    const done = expected.length === 0
      ? c.confirmedUserIds.length > 0
      : expected.every((id) => c.confirmedUserIds.includes(id));
    if (!done) return false;
    await repo.deleteConfirmation(roomId, c.message.id);
    // Keep it repliable for a while: people often answer right after confirming.
    await repo.putRecentMessage(roomId, c.message, config.replyWindowMs);
    hub.publish(roomId, { type: ServerEvents.CONFIRMATION_RESOLVED, data: { messageId: c.message.id } });
    return true;
  };

  /** Start tracking who has confirmed `message`: everyone in the room now, except its sender. */
  const trackConfirmation = async (roomId, message) => {
    const expectedUserIds = (await repo.listMembers(roomId)).map((m) => m.userId).filter((id) => id !== message.senderId);
    await repo.putConfirmation(roomId, {
      message,
      expectedUserIds,
      confirmedUserIds: [],
      createdAt: message.sentAt,
      expiresAt: message.sentAt + config.confirmationTtlMs,
    });
  };

  const dropFromPendingConfirmations = async (roomId, userId) => {
    for (const c of await repo.listConfirmations(roomId)) {
      if (!c.expectedUserIds.includes(userId)) continue;
      c.expectedUserIds = c.expectedUserIds.filter((id) => id !== userId);
      await repo.putConfirmation(roomId, c);
      if (!(await resolveIfComplete(roomId, c))) {
        hub.publish(roomId, { type: ServerEvents.CONFIRMATION_UPDATED, data: confirmationView(c) });
      }
    }
  };

  const confirmationView = (c) => ({
    message: c.message,
    expectedUserIds: c.expectedUserIds,
    confirmedUserIds: c.confirmedUserIds,
    createdAt: c.createdAt,
  });

  // ---------- handlers ----------

  router.on(ClientEvents.HEARTBEAT, async (conn, _data, { requestId }) => {
    conn.send(ServerEvents.HEARTBEAT_ACK, { serverTime: now() }, requestId);
  });

  router.on(ClientEvents.JOIN_ROOM, async (conn, data, { requestId }) => {
    if (!isOptionalString(data.roomCode)) throw new ProtocolError(ErrorCodes.BAD_REQUEST, 'roomCode must be a string');
    const identity = await auth.verify(data.auth);

    let room;
    const code = normalizeRoomCode(data.roomCode);
    if (code) {
      room = await repo.getRoomByCode(code);
      if (!room) throw new ProtocolError(ErrorCodes.ROOM_NOT_FOUND, `No room with code ${code}`);
    } else if (data.create === true) {
      room = await createUniqueRoom();
    } else {
      throw new ProtocolError(ErrorCodes.BAD_REQUEST, 'Provide a roomCode or create: true');
    }

    const existing = await repo.getMember(room.roomId, identity.userId);
    if (!existing && (await repo.listMembers(room.roomId)).length >= config.maxRoomMembers) {
      throw new ProtocolError(ErrorCodes.ROOM_FULL, 'This room is full');
    }

    if (conn.roomId === room.roomId) hub.detach(room.roomId, conn); // re-join of same room: keep membership
    else if (conn.inRoom) await detach(conn, { explicit: true });

    cancelEmptyRoomTimer(room.roomId);
    conn.userId = identity.userId;
    conn.displayName = identity.displayName;
    conn.roomId = room.roomId;

    const t = now();
    const member = await repo.upsertMember(room.roomId, {
      userId: identity.userId,
      displayName: identity.displayName,
      presence: 'active',
      lastActiveAt: existing?.lastActiveAt ?? t,
      joinedAt: existing?.joinedAt ?? t,
    });
    const isFirstConnection = hub.connectionCount(room.roomId, identity.userId) === 0;
    hub.attach(room.roomId, conn);

    if (isFirstConnection || existing?.displayName !== identity.displayName) {
      hub.publish(room.roomId, { type: ServerEvents.MEMBER_JOINED, data: { member: publicMember(member) } }, {
        exceptUserId: identity.userId,
      });
    }

    conn.send(ServerEvents.ROOM_JOINED, {
      room: { roomId: room.roomId, roomCode: room.roomCode },
      self: publicMember(member),
      members: (await repo.listMembers(room.roomId)).map(publicMember),
      confirmations: (await repo.listConfirmations(room.roomId)).map(confirmationView),
      threads: await repo.listThreads(room.roomId),
      // There is no send cooldown. Older app builds still require the cooldown fields here and in send_ack.
      limits: { maxMessageChars: config.maxMessageChars, sendCooldownMs: 0 },
      cooldownUntil: 0,
      serverTime: t,
    }, requestId);
  });

  router.on(ClientEvents.LEAVE_ROOM, async (conn) => {
    requireRoom(conn);
    await detach(conn, { explicit: true });
  });

  router.on(ClientEvents.PRESENCE_UPDATE, async (conn, data) => {
    const roomId = requireRoom(conn);
    if (data.state !== 'active' && data.state !== 'idle') {
      throw new ProtocolError(ErrorCodes.BAD_REQUEST, 'state must be "active" or "idle"');
    }
    const patch = data.state === 'active' ? { presence: 'active', lastActiveAt: now() } : { presence: 'idle' };
    const m = await repo.updateMember(roomId, conn.userId, patch);
    if (!m) return;
    hub.publish(roomId, {
      type: ServerEvents.PRESENCE_UPDATE,
      data: { userId: m.userId, presence: m.presence, lastActiveAt: m.lastActiveAt },
    });
  });

  router.on(ClientEvents.SEND_MESSAGE, async (conn, data, { requestId }) => {
    const roomId = requireRoom(conn);
    const text = validateText(data.text);
    const requiresConfirmation = data.requiresConfirmation === true;
    const sender = await markActive(roomId, conn.userId);

    const message = {
      id: newId('msg'),
      roomId,
      kind: requiresConfirmation ? MessageKinds.CONFIRMATION : MessageKinds.NORMAL,
      senderId: conn.userId,
      senderName: sender?.displayName ?? conn.displayName,
      text,
      mentions: await sanitizeMentions(roomId, data.mentions, conn.userId),
      sentAt: now(),
    };

    if (requiresConfirmation) await trackConfirmation(roomId, message);
    await repo.putRecentMessage(roomId, message, config.replyWindowMs);

    hub.publish(roomId, { type: ServerEvents.MESSAGE, data: { message } }, { exceptUserId: conn.userId });
    conn.send(ServerEvents.SEND_ACK, {
      clientMessageId: typeof data.clientMessageId === 'string' ? data.clientMessageId : null,
      message,
      cooldownUntil: 0,
    }, requestId);
    if (sender) {
      hub.publish(roomId, {
        type: ServerEvents.PRESENCE_UPDATE,
        data: { userId: sender.userId, presence: sender.presence, lastActiveAt: sender.lastActiveAt },
      }, { exceptUserId: conn.userId });
    }
  });

  router.on(ClientEvents.CONFIRM_MESSAGE, async (conn, data) => {
    const roomId = requireRoom(conn);
    if (typeof data.messageId !== 'string') throw new ProtocolError(ErrorCodes.BAD_REQUEST, 'messageId is required');
    const c = await repo.getConfirmation(roomId, data.messageId);
    if (!c) throw new ProtocolError(ErrorCodes.NOT_FOUND, 'That confirmation is no longer pending');
    if (c.message.senderId === conn.userId) throw new ProtocolError(ErrorCodes.FORBIDDEN, 'You cannot confirm your own message');
    if (!c.confirmedUserIds.includes(conn.userId)) c.confirmedUserIds.push(conn.userId);
    await repo.putConfirmation(roomId, c);
    hub.publish(roomId, {
      type: ServerEvents.CONFIRMATION_UPDATED,
      data: { ...confirmationView(c), confirmedBy: conn.userId },
    });
    await resolveIfComplete(roomId, c);
  });

  router.on(ClientEvents.REPLY_THREAD, async (conn, data, { requestId }) => {
    const roomId = requireRoom(conn);
    if (!isOptionalString(data.threadId) || !isOptionalString(data.messageId)) {
      throw new ProtocolError(ErrorCodes.BAD_REQUEST, 'threadId / messageId must be strings');
    }
    if (!data.threadId && !data.messageId) throw new ProtocolError(ErrorCodes.BAD_REQUEST, 'threadId or messageId is required');
    const text = validateText(data.text);

    let thread = data.threadId ? await repo.getThread(roomId, data.threadId) : null;
    if (!thread && clearedThreads.get(data.threadId)?.roomId === roomId) {
      thread = clearedThreads.get(data.threadId);
      clearedThreads.delete(data.threadId);
    }
    let created = false;
    if (!thread && data.messageId) {
      thread = await repo.findThreadByRootMessage(roomId, data.messageId);
      if (!thread) {
        const root = (await repo.getRecentMessage(roomId, data.messageId))
          ?? (await repo.getConfirmation(roomId, data.messageId))?.message
          ?? null;
        if (!root || root.kind === MessageKinds.SYSTEM) {
          throw new ProtocolError(ErrorCodes.NOT_FOUND, 'That message has already faded and can no longer be replied to');
        }
        // Answering a confirmation that was itself sent in a thread continues that thread.
        thread = root.threadId ? await repo.getThread(roomId, root.threadId) : null;
        if (!thread) {
          thread = { id: newId('thr'), roomId, root, replies: [], createdAt: now(), createdBy: conn.userId };
          created = true;
        }
      }
    }
    if (!thread) throw new ProtocolError(ErrorCodes.NOT_FOUND, 'That thread was closed');

    const requiresConfirmation = data.requiresConfirmation === true;
    const sender = await markActive(roomId, conn.userId);
    const reply = {
      id: newId('rep'),
      senderId: conn.userId,
      senderName: sender?.displayName ?? conn.displayName,
      text,
      sentAt: now(),
      ...(requiresConfirmation && { requiresConfirmation }),
    };
    thread.replies.push(reply);
    await repo.putThread(roomId, thread);
    scheduleThreadClear(roomId, thread.id);

    // A confirmation reply is in the thread and is also tracked like any other
    // confirmation, under the reply's id.
    let message;
    if (requiresConfirmation) {
      message = {
        id: reply.id,
        roomId,
        kind: MessageKinds.CONFIRMATION,
        senderId: reply.senderId,
        senderName: reply.senderName,
        text,
        mentions: [],
        sentAt: reply.sentAt,
        threadId: thread.id,
      };
      await trackConfirmation(roomId, message);
    }

    hub.publish(roomId, {
      type: ServerEvents.THREAD_UPDATED,
      data: { thread, reason: created ? 'created' : 'reply', reply },
    });
    // After thread_updated, so clients already have the thread it belongs to.
    if (message) hub.publish(roomId, { type: ServerEvents.MESSAGE, data: { message } }, { exceptUserId: conn.userId });
    conn.send(ServerEvents.SEND_ACK, {
      clientMessageId: typeof data.clientMessageId === 'string' ? data.clientMessageId : null,
      ...(message && { message }),
      threadId: thread.id,
      cooldownUntil: 0,
    }, requestId);
  });

  router.on(ClientEvents.CLOSE_THREAD, async (conn, data) => {
    const roomId = requireRoom(conn);
    if (typeof data.threadId !== 'string') throw new ProtocolError(ErrorCodes.BAD_REQUEST, 'threadId is required');
    const deleted = await repo.deleteThread(roomId, data.threadId);
    if (!deleted) return; // already closed by someone else: idempotent
    hub.publish(roomId, {
      type: ServerEvents.THREAD_CLOSED,
      data: { threadId: data.threadId, closedBy: conn.userId },
    });
    // Ephemeral note that behaves like a normal, unsaved message.
    hub.publish(roomId, {
      type: ServerEvents.MESSAGE,
      data: {
        message: {
          id: newId('sys'),
          roomId,
          kind: MessageKinds.SYSTEM,
          senderId: conn.userId,
          senderName: conn.displayName,
          text: `${conn.displayName} deleted thread`,
          mentions: [],
          sentAt: now(),
        },
      },
    }, { exceptUserId: conn.userId });
  });

  return {
    router,
    onDisconnect: (conn) => detach(conn, { explicit: false }),
    dispose: () => {
      for (const t of emptyRoomTimers.values()) clearTimeout(t);
      emptyRoomTimers.clear();
      for (const t of threadTimers.values()) clearTimeout(t);
      threadTimers.clear();
      clearedThreads.clear();
    },
  };
}
