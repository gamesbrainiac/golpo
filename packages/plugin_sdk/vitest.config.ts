import { defineConfig } from 'vitest/config';

export default defineConfig({
  test: {
    include: ['test/**/*.test.ts'],
    environment: 'node',
    // The default 5 s is too short when the gate runs beside other work:
    // tests that start the WebAssembly engine or the bundler timed out
    // under load although they pass in well under a second when idle.
    testTimeout: 30_000,
  },
});
