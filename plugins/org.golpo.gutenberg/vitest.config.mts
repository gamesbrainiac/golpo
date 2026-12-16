import { defineConfig } from 'vitest/config';

export default defineConfig({
  test: {
    include: ['test/**/*.test.ts'],
    environment: 'node',
    // Each test starts the WebAssembly engine; the default 5 s is too short when the gate runs beside other work.
    testTimeout: 30_000,
  },
});
