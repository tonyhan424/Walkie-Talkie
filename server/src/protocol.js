// Wire protocol shared with the macOS client (see Sources/WalkieKit/Core/Protocol).
// Every frame is JSON: { "type": string, "data": object, "requestId"?: string }

export const ClientEvents = Object.freeze({
  JOIN_ROOM: 'join_room',
  LEAVE_ROOM: 'leave_room',
  PRESENCE_UPDATE: 'presence_update',
  SEND_MESSAGE: 'send_message',
  CONFIRM_MESSAGE: 'confirm_message',
  REPLY_THREAD: 'reply_thread',
  CLOSE_THREAD: 'close_thread',
  HEARTBEAT: 'heartbeat',
});

export const ServerEvents = Object.freeze({
  ROOM_JOINED: 'room_joined',
  MEMBER_JOINED: 'member_joined',
  MEMBER_LEFT: 'member_left',
  PRESENCE_UPDATE: 'presence_update',
  MESSAGE: 'message',
  SEND_ACK: 'send_ack',
  CONFIRMATION_UPDATED: 'confirmation_updated',
  CONFIRMATION_RESOLVED: 'confirmation_resolved',
  THREAD_UPDATED: 'thread_updated',
  THREAD_CLOSED: 'thread_closed',
  HEARTBEAT_ACK: 'heartbeat_ack',
  ERROR: 'error',
});

export const MessageKinds = Object.freeze({
  NORMAL: 'normal',
  CONFIRMATION: 'confirmation',
  /** Server-generated ephemeral notes, e.g. "{Name} deleted thread". */
  SYSTEM: 'system',
  THREAD_REPLY: 'thread_reply',
});

export const ErrorCodes = Object.freeze({
  BAD_REQUEST: 'bad_request',
  UNKNOWN_EVENT: 'unknown_event',
  NOT_IN_ROOM: 'not_in_room',
  ROOM_NOT_FOUND: 'room_not_found',
  ROOM_FULL: 'room_full',
  AUTH_FAILED: 'auth_failed',
  TOO_LONG: 'too_long',
  EMPTY: 'empty',
  COOLDOWN: 'cooldown',
  NOT_FOUND: 'not_found',
  FORBIDDEN: 'forbidden',
});

/** Error thrown by handlers; the router turns it into an `error` frame. */
export class ProtocolError extends Error {
  constructor(code, message, extra = {}) {
    super(message);
    this.code = code;
    this.extra = extra;
  }
}

export const isString = (v) => typeof v === 'string';
export const isOptionalString = (v) => v === undefined || v === null || typeof v === 'string';

/** Collapse whitespace, strip control characters, trim. Plain text only. */
export function sanitizeText(raw) {
  if (!isString(raw)) return '';
  // eslint-disable-next-line no-control-regex
  return raw.replace(/[\u0000-\u001F\u007F]/g, ' ').replace(/\s+/g, ' ').trim();
}

/** Length in user-perceived characters (grapheme clusters) to match Swift's String.count. */
const segmenter = new Intl.Segmenter(undefined, { granularity: 'grapheme' });
export function charCount(text) {
  let n = 0;
  for (const _ of segmenter.segment(text)) n += 1;
  return n;
}
