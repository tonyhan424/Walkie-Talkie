import { randomBytes, randomInt } from 'node:crypto';

/** Opaque, URL-safe identifiers. Clients must treat these as uninterpreted strings. */
export const newId = (prefix) => `${prefix}_${randomBytes(12).toString('base64url')}`;

export function newRoomCode(length, alphabet) {
  let code = '';
  for (let i = 0; i < length; i += 1) code += alphabet[randomInt(alphabet.length)];
  return code;
}

export const normalizeRoomCode = (code) => (typeof code === 'string' ? code.trim().toUpperCase() : '');
