import { sendJson } from '../http/json.ts';
import type { RouteModule } from '../service.ts';

export const SCHEME = 'golpo-mock-aes';

/** The wording the mock-store spec requires; also in the README and (later) on licence responses. */
export const NO_THIRD_PARTY_DRM_STATEMENT =
  'This service implements no third-party DRM and cannot be used to decrypt any third-party content. ' +
  'It is not Audible or any other store.';

export const SCHEME_STATEMENT =
  "This service implements Golpo's own test scheme: standard AES-256-CTR with content keys delivered by a licence endpoint.";

export const aboutRoutes: RouteModule = ({ version }) => [
  {
    method: 'GET',
    path: '/about',
    handler: ({ res }) =>
      sendJson(res, 200, {
        name: 'Golpo mock store',
        description: 'A Golpo test fixture that imitates an audiobook store for automated tests.',
        version,
        scheme: SCHEME,
        schemeStatement: SCHEME_STATEMENT,
        statement: NO_THIRD_PARTY_DRM_STATEMENT,
        notice: 'Test fixture only: never deploy this service publicly.',
      }),
  },
];
