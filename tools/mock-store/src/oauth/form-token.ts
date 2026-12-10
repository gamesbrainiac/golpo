import { createHmac } from 'node:crypto';
import { safeEqual } from '../http/control.ts';

/** The request parameters a form token is bound to. */
export interface BoundParams {
  clientId: string;
  redirectUri: string;
  state: string;
  codeChallenge: string;
  codeChallengeMethod: string;
}

export const FORM_TOKEN_TTL_MS = 10 * 60 * 1000;

/**
 * Stateless protection against cross-site (login CSRF) form submission: the page carries
 * `v1.<expiry>.<mac>` where the MAC is HMAC-SHA256 over the expiry and the validated request parameters,
 * keyed with a per-process random secret. A form posted from another site cannot know the token, a token
 * from one request does not verify for different parameters, and it expires. Nothing is stored.
 */
export class FormTokens {
  readonly #secret: Buffer;

  constructor(secret: Buffer) {
    this.#secret = secret;
  }

  #mac(expiresAt: number, p: BoundParams): string {
    const data = JSON.stringify([expiresAt, p.clientId, p.redirectUri, p.state, p.codeChallenge, p.codeChallengeMethod]);
    return createHmac('sha256', this.#secret).update(data).digest('base64url');
  }

  issue(now: number, p: BoundParams): string {
    const expiresAt = now + FORM_TOKEN_TTL_MS;
    return `v1.${expiresAt}.${this.#mac(expiresAt, p)}`;
  }

  verify(token: string, now: number, p: BoundParams): boolean {
    const m = /^v1\.(\d{1,16})\.([A-Za-z0-9_-]{43})$/.exec(token);
    if (!m) return false;
    const expiresAt = Number(m[1]);
    // Check the MAC first and the expiry second, both always evaluated.
    const macOk = safeEqual(m[2] as string, this.#mac(expiresAt, p));
    return macOk && expiresAt > now;
  }
}
