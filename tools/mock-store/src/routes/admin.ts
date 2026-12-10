import { requireControlToken } from '../http/control.ts';
import { sendJson } from '../http/json.ts';
import type { RouteModule } from '../service.ts';

/** Admin interface, every route behind the control token. Later tasks add faults and config here. */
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
];
