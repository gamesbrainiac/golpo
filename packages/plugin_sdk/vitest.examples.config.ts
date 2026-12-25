// The config of the tests of the worked examples under `docs/plugins/examples/<capability>/test/`.
// `npm run test:docs` starts vitest with it (`--root docs/plugins/examples`), for each example a page uses.
// The examples import `@golpoaudio/plugin-sdk` as an author's project does; here it is the SDK's own source.
import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vitest/config';

export default defineConfig({
  // Keep vitest's cache out of docs/plugins: tests copy that tree, and a cache changing under the copy breaks them.
  cacheDir: fileURLToPath(new URL('./node_modules/.vite-examples', import.meta.url)),
  resolve: { alias: { '@golpoaudio/plugin-sdk': fileURLToPath(new URL('./src/index.ts', import.meta.url)) } },
  test: {
    include: ['*/test/**/*.test.ts'],
    // No module cache on disk: its default place is `node_modules/` under the root, which here is inside docs/plugins.
    fsModuleCache: false,
    environment: 'node',
    testTimeout: 30_000,
  },
});
