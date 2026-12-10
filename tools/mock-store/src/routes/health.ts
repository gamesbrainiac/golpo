import { sendJson } from '../http/json.ts';
import type { RouteModule } from '../service.ts';

/** Cheap liveness probe: touches no state. */
export const healthRoutes: RouteModule = () => [
  {
    method: 'GET',
    path: '/healthz',
    handler: ({ res }) => sendJson(res, 200, { status: 'ok' }),
  },
];
