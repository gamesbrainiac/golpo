import { createApp } from './app.ts';
import { configFromEnv } from './config.ts';

/** Starts the service from the environment and stops it gracefully on SIGINT or SIGTERM. */
async function main(): Promise<void> {
  const config = configFromEnv();
  const app = createApp({ ...config, log: (line) => console.log(`${new Date().toISOString()} ${line}`) });
  const { url } = await app.listen();
  console.log(`Golpo mock store (test fixture, never deploy publicly) listening on ${url}`);
  if (config.controlToken === null) {
    console.log('admin interface disabled: set MOCK_STORE_CONTROL_TOKEN to enable it');
  }
  const stop = (signal: string): void => {
    console.log(`${signal}: shutting down`);
    void app.close().then(() => process.exit(0));
  };
  process.once('SIGINT', () => stop('SIGINT'));
  process.once('SIGTERM', () => stop('SIGTERM'));
}

main().catch((e: unknown) => {
  console.error(e instanceof Error ? e.message : e);
  process.exit(1);
});
