import { ErrorCodes, ProtocolError, sanitizeText, charCount } from './protocol.js';
import { newId } from './ids.js';

/**
 * AuthVerifier seam. v1 ships an anonymous display-name verifier; a v2
 * GoogleAuthVerifier would check `auth.token` and return the account's stable id.
 *
 * verify(auth) -> Promise<{ userId: string, displayName: string, provider: string }>
 */
export class AnonymousAuthVerifier {
  constructor({ maxDisplayNameChars }) {
    this.maxDisplayNameChars = maxDisplayNameChars;
  }

  async verify(auth) {
    if (!auth || typeof auth !== 'object') throw new ProtocolError(ErrorCodes.AUTH_FAILED, 'Missing auth');
    const displayName = sanitizeText(auth.displayName);
    if (!displayName) throw new ProtocolError(ErrorCodes.AUTH_FAILED, 'Display name is required');
    if (charCount(displayName) > this.maxDisplayNameChars) {
      throw new ProtocolError(ErrorCodes.AUTH_FAILED, `Display name is limited to ${this.maxDisplayNameChars} characters`);
    }
    // Anonymous clients keep a random device-scoped id so reconnects map to the same member.
    const claimed = typeof auth.userId === 'string' && /^usr_[A-Za-z0-9_-]{8,64}$/.test(auth.userId) ? auth.userId : null;
    return { userId: claimed ?? newId('usr'), displayName, provider: 'anonymous' };
  }
}

/** Routes each auth payload to the verifier for its provider. */
export class AuthRegistry {
  constructor(verifiers) {
    this.verifiers = verifiers; // { anonymous: AnonymousAuthVerifier, google?: ... }
  }

  async verify(auth) {
    const provider = auth?.provider ?? 'anonymous';
    const verifier = this.verifiers[provider];
    if (!verifier) throw new ProtocolError(ErrorCodes.AUTH_FAILED, `Unsupported auth provider "${provider}"`);
    return verifier.verify(auth);
  }
}
