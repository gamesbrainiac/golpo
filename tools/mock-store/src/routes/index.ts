import type { RouteModule } from '../service.ts';
import { aboutRoutes } from './about.ts';
import { accountRoutes } from './account.ts';
import { adminRoutes } from './admin.ts';
import { catalogueRoutes } from './catalogue.ts';
import { downloadRoutes } from './downloads.ts';
import { healthRoutes } from './health.ts';
import { libraryRoutes } from './library.ts';
import { licenceRoutes } from './licence.ts';
import { oauthRoutes } from './oauth.ts';
import { pluginRoutes } from './plugins.ts';
import { purchaseRoutes } from './purchases.ts';
import { tokenRoutes } from './token.ts';

/** Every route module of the service. A later task adds its module file and one line here. */
export const routeModules: readonly RouteModule[] = [
  healthRoutes,
  libraryRoutes,
  licenceRoutes,
  aboutRoutes,
  accountRoutes,
  adminRoutes,
  catalogueRoutes,
  downloadRoutes,
  oauthRoutes,
  pluginRoutes,
  purchaseRoutes,
  tokenRoutes,
];
