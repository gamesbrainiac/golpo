import {
  DEFAULT_DELAY_MS,
  DEFAULT_RETRY_AFTER_SECONDS,
  FAULT_KINDS,
  MAX_CHAPTER_INDEX,
  MAX_DELAY_MS,
  MAX_FAULT_TIMES,
  MAX_RETRY_AFTER_SECONDS,
} from '../faults.ts';
import type { Fault, FaultKind } from '../faults.ts';
import { requireControlToken } from '../http/control.ts';
import { HttpError } from '../http/errors.ts';
import { readJsonObject, sendJson } from '../http/json.ts';
import type { RouteModule } from '../service.ts';
import { queryParams } from './catalogue.ts';

/** Longest download URL lifetime the admin interface accepts (one day). */
export const MAX_DOWNLOAD_URL_TTL_SECONDS = 86_400;

const MAX_FAULT_BODY_BYTES = 1024;
/** Which optional fields each fault accepts besides `fault`, `account` and `times`. */
const FAULT_PARAMS: Record<FaultKind, readonly string[]> = {
  'expired-token': [],
  'rate-limit': ['retryAfterSeconds'],
  'slow-response': ['delayMs'],
  'corrupt-file': ['chapter'],
  'insufficient-credit': [],
};

function intField(body: Record<string, unknown>, name: string, min: number, max: number): number | undefined {
  const value = body[name];
  if (value === undefined) return undefined;
  if (typeof value !== 'number' || !Number.isInteger(value) || value < min || value > max) {
    throw new HttpError(400, 'invalid-request', `${name} must be an integer from ${min} to ${max}`);
  }
  return value;
}

/**
 * Admin interface, every route behind the control token (`X-Control-Token` header only, compared in constant
 * time; 403 `admin-disabled` when no token is configured). Faults (REF-412): `GET|POST|DELETE /admin/faults`.
 */
export const adminRoutes: RouteModule = ({ config, store }) => {
  /** An account named by its seeded username or id, or null for the global scope; 404 for an unknown one. */
  const accountIdOf = (name: unknown): string | null => {
    if (name === undefined || name === null) return null;
    if (typeof name !== 'string') throw new HttpError(400, 'invalid-request', 'account must be a seeded username or id, or null for a global fault');
    const account = store.state.accounts.find((a) => a.username === name || a.id === name);
    if (!account) throw new HttpError(404, 'unknown-account', 'no such account');
    return account.id;
  };
  const view = (f: Fault) => ({
    fault: f.kind,
    account: f.accountId === null ? null : (store.state.accounts.find((a) => a.id === f.accountId)?.username ?? null),
    times: f.remaining,
    ...(f.retryAfterSeconds === undefined ? {} : { retryAfterSeconds: f.retryAfterSeconds }),
    ...(f.delayMs === undefined ? {} : { delayMs: f.delayMs }),
    ...(f.chapter === undefined ? {} : { chapter: f.chapter }),
  });

  return [
    {
      method: 'POST',
      path: '/admin/reset',
      handler: ({ req, res }) => {
        requireControlToken(config, req);
        store.reset();
        sendJson(res, 200, { status: 'reset' });
      },
    },
    {
      // Runtime settings for tests (REF-410: the lifetime of download URLs issued from now on). Reset restores them.
      method: 'POST',
      path: '/admin/config',
      handler: async ({ req, res }) => {
        requireControlToken(config, req);
        const body = await readJsonObject(req, 1024, { rejectDuplicateKeys: true });
        const names = Object.keys(body);
        const ttl = body['downloadUrlTtlSeconds'];
        if (
          names.length !== 1 ||
          names[0] !== 'downloadUrlTtlSeconds' ||
          typeof ttl !== 'number' ||
          !Number.isInteger(ttl) ||
          ttl < 1 ||
          ttl > MAX_DOWNLOAD_URL_TTL_SECONDS
        ) {
          throw new HttpError(400, 'invalid-request', `the body must be {"downloadUrlTtlSeconds": 1..${MAX_DOWNLOAD_URL_TTL_SECONDS}}`);
        }
        store.state.settings.downloadUrlTtlSeconds = ttl;
        sendJson(res, 200, { downloadUrlTtlSeconds: ttl });
      },
    },
    {
      method: 'GET',
      path: '/admin/faults',
      handler: ({ req, res, url }) => {
        requireControlToken(config, req);
        queryParams(url, []);
        sendJson(res, 200, { faults: store.state.faults.map(view) });
      },
    },
    {
      // Switches one fault on, replacing the one of the same kind and scope.
      method: 'POST',
      path: '/admin/faults',
      handler: async ({ req, res }) => {
        requireControlToken(config, req);
        const body = await readJsonObject(req, MAX_FAULT_BODY_BYTES, { rejectDuplicateKeys: true });
        const kind = FAULT_KINDS.find((k) => k === body['fault']);
        if (kind === undefined) throw new HttpError(400, 'invalid-request', `fault must be one of ${FAULT_KINDS.join(', ')}`);
        const allowed = ['fault', 'account', 'times', ...FAULT_PARAMS[kind]];
        for (const name of Object.keys(body)) {
          if (!allowed.includes(name)) throw new HttpError(400, 'invalid-request', `unknown field ${JSON.stringify(name)} for the ${kind} fault`);
        }
        const accountId = accountIdOf(body['account']);
        const fault: Fault = { kind, accountId, remaining: intField(body, 'times', 1, MAX_FAULT_TIMES) ?? null };
        if (kind === 'rate-limit') {
          fault.retryAfterSeconds = intField(body, 'retryAfterSeconds', 1, MAX_RETRY_AFTER_SECONDS) ?? DEFAULT_RETRY_AFTER_SECONDS;
        }
        if (kind === 'slow-response') fault.delayMs = intField(body, 'delayMs', 1, MAX_DELAY_MS) ?? DEFAULT_DELAY_MS;
        if (kind === 'corrupt-file') {
          const chapter = intField(body, 'chapter', 0, MAX_CHAPTER_INDEX);
          if (chapter !== undefined) fault.chapter = chapter;
        }
        const state = store.state;
        state.faults = [...state.faults.filter((f) => !(f.kind === kind && f.accountId === accountId)), fault];
        sendJson(res, 201, view(fault));
      },
    },
    {
      // Clears faults: all of them, or those of one account (`account=`), the global ones (`global=true`), one kind (`fault=`).
      method: 'DELETE',
      path: '/admin/faults',
      handler: ({ req, res, url }) => {
        requireControlToken(config, req);
        const query = queryParams(url, ['account', 'global', 'fault']);
        const global = query.get('global');
        if (global !== undefined && global !== 'true') throw new HttpError(400, 'invalid-parameter', 'global must be true');
        if (global !== undefined && query.has('account')) throw new HttpError(400, 'invalid-parameter', 'account and global cannot be combined');
        const kindName = query.get('fault');
        const kind = kindName === undefined ? undefined : FAULT_KINDS.find((k) => k === kindName);
        if (kindName !== undefined && kind === undefined) {
          throw new HttpError(400, 'invalid-parameter', `fault must be one of ${FAULT_KINDS.join(', ')}`);
        }
        const scoped = query.has('account') ? accountIdOf(query.get('account')) : undefined;
        const state = store.state;
        const hit = (f: Fault): boolean =>
          (kind === undefined || f.kind === kind) && (global !== undefined ? f.accountId === null : scoped === undefined || f.accountId === scoped);
        const cleared = state.faults.filter(hit).length;
        state.faults = state.faults.filter((f) => !hit(f));
        sendJson(res, 200, { cleared });
      },
    },
  ];
};
