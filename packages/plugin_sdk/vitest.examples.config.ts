// The config of the tests of the worked examples under `docs/plugins/examples/<capability>/test/`.
// `npm run test:docs` starts vitest with it (`--root docs/plugins/examples`), for each example a page uses.
// The examples import `@golpo/plugin-sdk` as an author's project does; here it is the SDK's own source.
import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vitest/config';

export default defineConfig({
  resolve: { alias: { '@golpo/plugin-sdk': fileURLToPath(new URL('./src/index.ts', import.meta.url)) } },
  test: {
    include: ['*/test/**/*.test.ts'],
    environment: 'node',
    testTimeout: 30_000,
  },
});
