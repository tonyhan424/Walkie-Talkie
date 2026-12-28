// Central server configuration. Every value can be overridden with an env var
// so deployments can tune limits without code changes.

const num = (name, fallback) => {
  const raw = process.env[name];
  if (raw === undefined || raw === '') return fallback;
  const n = Number(raw);
  if (!Number.isFinite(n)) throw new Error(`Env ${name} must be a number, got "${raw}"`);
  return n;
};

export const config = Object.freeze({
  host: process.env.HOST ?? '0.0.0.0',
  port: num('PORT', 8787),

  /** Max characters per message / reply (enforced server-side; clients mirror it). */
  maxMessageChars: num('MAX_MESSAGE_CHARS', 140),

  /** Room codes are short, human-typable, and avoid ambiguous glyphs (0/O, 1/I/L). */
  roomCodeLength: num('ROOM_CODE_LENGTH', 6),
  roomCodeAlphabet: 'ABCDEFGHJKMNPQRSTUVWXYZ23456789',

  /** Max display-name length. */
  maxDisplayNameChars: num('MAX_DISPLAY_NAME_CHARS', 24),
  /** Max members per room. */
  maxRoomMembers: num('MAX_ROOM_MEMBERS', 50),

  /**
   * Normal messages are never persisted. The relay keeps each one in memory only
   * long enough for a teammate to promote it into a thread by replying.
   */
  replyWindowMs: num('REPLY_WINDOW_MS', 120_000),
  /** Pending confirmations expire after this long even if not everyone confirmed. */
  confirmationTtlMs: num('CONFIRMATION_TTL_MS', 24 * 60 * 60 * 1000),
  /** Threads clear this long after their last message, unless a confirmation in them is still pending. */
  threadTtlMs: num('THREAD_TTL_MS', 5 * 60 * 1000),
  /** Empty rooms (and their threads) are discarded after this grace period. */
  emptyRoomTtlMs: num('EMPTY_ROOM_TTL_MS', 30 * 60 * 1000),

  /** Sockets that send nothing (not even a heartbeat) for this long are dropped. */
  heartbeatTimeoutMs: num('HEARTBEAT_TIMEOUT_MS', 60_000),
  /** Max inbound frame size in bytes. */
  maxPayloadBytes: num('MAX_PAYLOAD_BYTES', 8 * 1024),
});
