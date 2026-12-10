// @ts-check
// Test helper (REF-111): runs scripts through the harness engine at the C API
// level (EngineSandbox) inside a worker with the engine worker's machine
// stack, and returns the shim's raw outcomes (status code, JSON text, reason,
// detail, path, fault). Used to run the shared sandbox vectors exactly as the
// Dart test drives the native shim (packages/golpo_plugin_host/test/native/
// sandbox_vectors_test.dart). Plain JavaScript so a worker can load it.
import { parentPort, workerData } from 'node:worker_threads';
import { QJS } from '../../src/harness/engine-constants.g.js';
import { EngineSandbox } from '../../src/harness/engine-wasm.js';

/**
 * @typedef {object} RawJob
 * @property {string} script
 * @property {string} [argsJson]
 * @property {boolean} [installHost] install `host` (no members) before the script
 * @property {boolean} [evalOnly] return the script's completion value instead of calling `result`
 */

/**
 * @typedef {object} RawOutcome
 * @property {import('../../src/harness/engine-wasm.js').ShimResult} result
 * @property {number} fault the sandbox's sticky fault afterwards
 * @property {import('../../src/harness/engine-wasm.js').ShimResult} evaluated
 * @property {string} [crash] a JavaScript exception out of the wasm (a trap or a host stack overflow)
 */

/**
 * @param {{ memoryBytes: number, stackBytes: number, cpuBudgetMs: number }} limits
 * @param {string} apiVersion
 * @param {RawJob} job
 * @returns {RawOutcome}
 */
function run(limits, apiVersion, job) {
  const sb = EngineSandbox.create(limits, { module: workerData.module });
  /** @type {import('../../src/harness/engine-wasm.js').ShimResult} */
  let evaluated = { code: -1, json: null, name: '', message: '', stack: '', reason: 0, detail: 0, path: null };
  try {
    if (job.installHost !== false) {
      const installed = sb.installHost(apiVersion);
      if (installed.code !== QJS.OK) return { result: installed, fault: sb.fault, evaluated };
    }
    evaluated = sb.eval(job.script, { file: 'bundle.js', strict: true });
    if (job.evalOnly === true) return { result: evaluated, fault: sb.fault, evaluated };
    let r = sb.call('result', job.argsJson ?? '[]');
    while (r.code === QJS.PENDING) {
      const [jobs, executed] = sb.runJobs(1 << 20);
      if (jobs.code !== QJS.OK) {
        r = jobs;
        break;
      }
      r = sb.poll();
      if (r.code === QJS.PENDING && executed === 0) break;
    }
    return { result: r, fault: sb.fault, evaluated };
  } catch (e) {
    return { result: evaluated, fault: -1, evaluated, crash: String(e) };
  } finally {
    sb.free();
  }
}

if (parentPort !== null) {
  const port = parentPort;
  port.on('message', (/** @type {{ limits: { memoryBytes: number, stackBytes: number, cpuBudgetMs: number }, apiVersion: string, jobs: RawJob[] }} */ m) => {
    port.postMessage(m.jobs.map((job) => run(m.limits, m.apiVersion, job)));
  });
}
