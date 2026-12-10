// Calls one entry point of a plugin bundle in the plugin SDK's harness engine
// (packages/plugin_sdk/dist, REF-111) and reports like a CLI: host.log entries
// and the JSON result on stdout, exit 0; a plugin-fault on stderr with its
// code, reason and detail, exit 1.
//
// With an options file (REF-112) the plugin's host.fetch is the SDK's mock fetch: answered from
// the fixture directory, an unmatched request fails the run with the SDK's diagnostic, and with
// `record` set the real requests of record mode go to a loopback server standing in for the
// Internet (the SDK's real Node transport, scheme and host rewritten), saved to the directory.
//
// Usage: node harness-call.mjs <sdk dist/index.js> <bundle.js> <entry point> [args JSON array] [options.json]
//   options: { allowlist: string[], fixturesDir: string, record?: { secrets?: string[], live: { headers, json } } }
import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';

const [sdkIndex, bundleFile, entry, argsJson = '[]', optionsFile] = process.argv.slice(2);
const sdk = await import(pathToFileURL(sdkIndex).href);
const { HarnessEngine, PluginFault } = sdk;
const options = optionsFile ? JSON.parse(readFileSync(optionsFile, 'utf8')) : undefined;

let liveServer;
let mock;
if (options) {
  let record;
  if (options.record) {
    // The author's machine, not CI: this stands in for `golpo-plugin test --record`.
    const { live } = options.record;
    liveServer = createServer((req, res) => {
      res.writeHead(200, { 'Content-Type': 'application/json', ...live.headers });
      res.end(JSON.stringify(live.json));
      req.resume();
    });
    await new Promise((resolve) => liveServer.listen(0, '127.0.0.1', resolve));
    const { port } = liveServer.address();
    record = {
      env: {},
      secrets: options.record.secrets ?? [],
      transport: (request, limits) =>
        sdk.nodeTransport({ ...request, url: request.url.replace(/^https:\/\/[^/]+/, `http://127.0.0.1:${port}`) }, limits),
      onEvent: (e) => process.stdout.write(`recorded ${e.request} -> ${e.status}\n`),
    };
  }
  mock = new sdk.MockFetch({
    allowlist: options.allowlist,
    fixturesDir: options.fixturesDir,
    ...(record ? { record } : {}),
  });
}

const onLog = (e) => {
  const [message, fields] = e.args;
  const level = e.member.slice('log.'.length);
  process.stdout.write(`[${level}] ${typeof message === 'string' ? message : JSON.stringify(message)}`);
  process.stdout.write(fields === undefined ? '\n' : ` ${JSON.stringify(fields)}\n`);
};

let engine;
try {
  engine = await HarnessEngine.load(readFileSync(bundleFile), {
    entryPoints: [entry],
    onLog,
    ...(mock ? { hostMembers: sdk.MOCK_FETCH_MEMBERS, onHostCall: mock.onHostCall } : {}),
  });
  const result = await engine.call(entry, JSON.parse(argsJson));
  process.stdout.write(`${JSON.stringify(result)}\n`);
} catch (e) {
  if (!(e instanceof PluginFault)) throw e;
  process.stderr.write(`${e.code} reason ${e.reason}${e.entryPoint ? ` in ${e.entryPoint}` : ''}: ${e.detail}\n`);
  process.exitCode = 1;
} finally {
  await engine?.dispose();
  liveServer?.close();
  liveServer?.closeAllConnections();
}
// A request without a fixture fails the run even when the plugin swallowed the rejection.
try {
  mock?.assertNoUnmatched();
} catch (e) {
  process.stderr.write(`${e.message}\n`);
  process.exitCode = 1;
}
