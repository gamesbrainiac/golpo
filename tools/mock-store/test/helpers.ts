import { afterEach } from 'vitest';
import { createApp } from '../src/app.ts';
import type { App, AppOptions } from '../src/app.ts';

const running: App[] = [];

afterEach(async () => {
  await Promise.all(running.splice(0).map((a) => a.close(100)));
});

/** Starts the service on an ephemeral loopback port; stopped after each test. */
export async function start(options: AppOptions = {}): Promise<{ app: App; url: string }> {
  const app = createApp({ port: 0, ...options });
  running.push(app);
  const { url } = await app.listen();
  return { app, url };
}

export const TOKEN = 'test-control-token';
