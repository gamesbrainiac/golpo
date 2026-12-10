import type { IncomingMessage } from 'node:http';
import { createHash, timingSafeEqual } from 'node:crypto';
import type { Config } from '../config.ts';
import { HttpError } from './errors.ts';

export const CONTROL_HEADER = 'x-control-token';

/** Constant-time string comparison: both sides are hashed so lengths do not leak either. */
export function safeEqual(a: string, b: string): boolean {
  const ha = createHash('sha256').update(a).digest();
  const hb = createHash('sha256').update(b).digest();
  return timingSafeEqual(ha, hb);
}

/**
 * Guard for every admin route. 403 `admin-disabled` when no control token is configured (the admin
 * interface is never open by default), 401 `unauthorized` when the header is missing or wrong.
 */
export function requireControlToken(config: Pick<Config, 'controlToken'>, req: IncomingMessage): void {
  if (config.controlToken === null) {
    throw new HttpError(403, 'admin-disabled', 'the admin interface is disabled: set MOCK_STORE_CONTROL_TOKEN');
  }
  const given = req.headers[CONTROL_HEADER];
  if (typeof given !== 'string' || !safeEqual(given, config.controlToken)) {
    throw new HttpError(401, 'unauthorized', `the ${CONTROL_HEADER} header is missing or wrong`, {
      'www-authenticate': 'X-Control-Token',
    });
  }
}
