// CLI entry: `node src/main.mjs`. Configuration by environment variables (all optional):
//   FAKE_RANGE_HOST  bind address, default 127.0.0.1 (the container image sets 0.0.0.0 and publishes loopback only)
//   FAKE_RANGE_PORT  port, default 8080
import { startFakeRangeServer } from './server.mjs';

const host = process.env.FAKE_RANGE_HOST ?? '127.0.0.1';
const port = Number(process.env.FAKE_RANGE_PORT ?? 8080);
if (!Number.isInteger(port) || port < 0 || port > 65535) {
  console.error(`fake-range-server: FAKE_RANGE_PORT must be 0 to 65535, got ${process.env.FAKE_RANGE_PORT}`);
  process.exit(2);
}

const { server, url } = await startFakeRangeServer({ host, port });
console.log(`fake-range-server listening on ${url} (bound to ${host})`);

for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => {
    server.closeAllConnections();
    server.close(() => process.exit(0));
  });
}
