// Calls one entry point of a plugin bundle in the plugin SDK's harness engine
// (packages/plugin_sdk/dist, REF-111) and reports like a CLI: host.log entries
// and the JSON result on stdout, exit 0; a plugin-fault on stderr with its
// code, reason and detail, exit 1.
//
// Usage: node harness-call.mjs <sdk dist/index.js> <bundle.js> <entry point> [args JSON array]
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

const [sdkIndex, bundleFile, entry, argsJson = '[]'] = process.argv.slice(2);
const { HarnessEngine, PluginFault } = await import(pathToFileURL(sdkIndex).href);

const onLog = (e) => {
  const [message, fields] = e.args;
  const level = e.member.slice('log.'.length);
  process.stdout.write(`[${level}] ${typeof message === 'string' ? message : JSON.stringify(message)}`);
  process.stdout.write(fields === undefined ? '\n' : ` ${JSON.stringify(fields)}\n`);
};

let engine;
try {
  engine = await HarnessEngine.load(readFileSync(bundleFile), { entryPoints: [entry], onLog });
  const result = await engine.call(entry, JSON.parse(argsJson));
  process.stdout.write(`${JSON.stringify(result)}\n`);
} catch (e) {
  if (!(e instanceof PluginFault)) throw e;
  process.stderr.write(`${e.code} reason ${e.reason}${e.entryPoint ? ` in ${e.entryPoint}` : ''}: ${e.detail}\n`);
  process.exitCode = 1;
} finally {
  await engine?.dispose();
}
