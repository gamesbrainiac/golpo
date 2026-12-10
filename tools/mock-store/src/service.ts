import type { Config } from './config.ts';
import type { ContentProtection } from './content/index.ts';
import type { Route } from './http/router.ts';
import type { Store } from './state/store.ts';

/** What every route module receives. Route modules read state through `store.state` on each request. */
export interface Service {
  readonly store: Store;
  readonly config: Config;
  /** Content keys, IVs, encryption and signed URLs (REF-410), keyed with the master secret. */
  readonly content: ContentProtection;
  /** Package version, reported by /about. */
  readonly version: string;
}

/** A route module: one file under src/routes/ exporting a function of this type. */
export type RouteModule = (service: Service) => Route[];
