import { requireControlToken } from '../http/control.ts';
import { HttpError } from '../http/errors.ts';
import { readJsonObject, sendJson } from '../http/json.ts';
import type { RouteModule } from '../service.ts';

/** Longest download URL lifetime the admin interface accepts (one day). */
export const MAX_DOWNLOAD_URL_TTL_SECONDS = 86_400;

/** Admin interface, every route behind the control token. Later tasks add faults here. */
export const adminRoutes: RouteModule = ({ config, store }) => [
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
];
