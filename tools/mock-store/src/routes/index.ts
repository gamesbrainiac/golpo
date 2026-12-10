import type { RouteModule } from '../service.ts';
import { aboutRoutes } from './about.ts';
import { adminRoutes } from './admin.ts';
import { catalogueRoutes } from './catalogue.ts';
import { healthRoutes } from './health.ts';
import { oauthRoutes } from './oauth.ts';

/** Every route module of the service. A later task adds its module file and one line here. */
export const routeModules: readonly RouteModule[] = [healthRoutes, aboutRoutes, adminRoutes, catalogueRoutes, oauthRoutes];
