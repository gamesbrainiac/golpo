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
// The host is the SDK's mock host (REF-113): the members the manifest is granted, as in the app, with the mock's
// storage, secure storage, settings and log. Without an options file it is the host of a plugin whose manifest declares
// nothing (no network, no secure storage). A call that fails because of a host.PluginError (one the plugin threw or a
// host refusal it did not catch) also prints `rejected with <code> reason <reason>`.
//
// Usage: node harness-call.mjs <sdk dist/index.js> <bundle.js> <entry point> [args JSON array] [options.json]
//   options: { manifest?: object, fixturesDir: string, record?: { secrets?: string[], live: { headers, json } } }
import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';

const [sdkIndex, bundleFile, entry, argsJson = '[]', optionsFile] = process.argv.slice(2);
const sdk = await import(pathToFileURL(sdkIndex).href);
const { HarnessEngine, PluginFault } = sdk;
const options = optionsFile ? JSON.parse(readFileSync(optionsFile, 'utf8')) : undefined;

let liveServer;
let record;
if (options) {
  if (options.record) {
    // The author's machine, not CI: this stands in for an author's own script using the `record` option of MockHost.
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
}

const onLog = (e) => {
  process.stdout.write(`[${e.level}] ${e.message}${e.fields === undefined ? '' : ` ${JSON.stringify(e.fields)}`}\n`);
};
const mock = new sdk.MockHost({
  manifest: options?.manifest ?? {},
  ...(options?.fixturesDir ? { fixturesDir: options.fixturesDir } : {}),
  ...(record ? { record } : {}),
  onLog,
});

let engine;
try {
  engine = await mock.load(readFileSync(bundleFile), { entryPoints: [entry] });
  const result = await engine.call(entry, JSON.parse(argsJson));
  process.stdout.write(`${JSON.stringify(result)}\n`);
} catch (e) {
  if (!(e instanceof PluginFault)) throw e;
  process.stderr.write(`${e.code} reason ${e.reason}${e.entryPoint ? ` in ${e.entryPoint}` : ''}: ${e.detail}\n`);
  const thrown = e.thrown;
  if (thrown?.origin !== undefined) {
    process.stderr.write(`rejected with ${thrown.code} reason ${thrown.reason ?? '(none)'} (a host.PluginError from the ${thrown.origin})\n`);
  }
  process.exitCode = 1;
} finally {
  await engine?.dispose();
  liveServer?.close();
  liveServer?.closeAllConnections();
}
// A request without a fixture fails the run even when the plugin swallowed the rejection.
try {
  mock.assertNoUnmatched();
} catch (e) {
  process.stderr.write(`${e.message}\n`);
  process.exitCode = 1;
}
