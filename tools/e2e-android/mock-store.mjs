// The mock store of a run with TARGET=emulator: started before the build, checked again before anything is installed,
// stopped at the end. The scripts are those of `make mock-store-emulator-up`; both services listen on all interfaces and
// drop what does not come from this computer, and the store's admin interface has a random token for each run (node.sh). A store that is not healthy ends the run with its log.
//
// For the tests: E2E_STORE and E2E_DNS (scripts in place of node.sh and dns.sh), E2E_STORE_PORT, MOCK_STORE_RUN_DIR.
import { copyFileSync, existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { repoRoot } from './fixtures.mjs';
import { E2eError, run, say } from './runner.mjs';

const env = process.env;
const STORE = env.E2E_STORE ?? join(repoRoot, 'tools/mock-store/node.sh');
const DNS = env.E2E_DNS ?? join(repoRoot, 'tools/mock-store/dns/dns.sh');
const RUN_DIR = env.MOCK_STORE_RUN_DIR || join(repoRoot, 'build');
// The logs of the services, and the names they are kept under.
const LOGS = [
  { script: STORE, log: join(RUN_DIR, 'mock-store-node.log'), kept: 'store-service.log' },
  { script: DNS, log: join(RUN_DIR, 'mock-store-dns.log'), kept: 'store-dns.log' },
];
// The app connects to port 443 only, and macOS gives an ordinary process that port on all interfaces only.
const STORE_ENV = { ...env, MOCK_STORE_BIND: '0.0.0.0', MOCK_STORE_PORT: env.E2E_STORE_PORT ?? '443' };
// Never the caller's: the token has to be a new one, and only this computer may connect.
delete STORE_ENV.MOCK_STORE_CONTROL_TOKEN;
delete STORE_ENV.MOCK_STORE_ALLOW_NETWORK;

export class MockStore {
  #signal;
  #out;
  /** What this run started, and so has to stop: never a store that ran before. */
  #started = [];

  constructor({ signal, out }) {
    this.#signal = signal;
    this.#out = out;
  }

  async #script(script, verb, { cleanup = false } = {}) {
    const r = await run('sh', [script, verb], { signal: cleanup ? undefined : this.#signal, timeout: 120_000, env: STORE_ENV });
    return { ...r, text: `${r.bytes.toString('utf8')}${r.stderr}`.trim() };
  }

  async #start(script, what) {
    this.#started.push(script);
    const r = await this.#script(script, 'start');
    if (r.status === 0) return;
    if (r.text.includes('already running')) {
      this.#started.pop();
      throw new E2eError(`refused: ${what} already runs; a run needs a fresh one, so stop it with make mock-store-emulator-down`, 2);
    }
    say(r.text);
    throw new E2eError(`${what} is not healthy (its log is above); no journey was run`);
  }

  async start() {
    say('starting the mock store and its DNS responder; they answer this computer only');
    await this.#start(STORE, 'the mock store');
    await this.#start(DNS, 'the DNS responder');
  }

  /** Throws, with the log, unless the store still answers its health check. */
  async requireHealthy() {
    const r = await this.#script(STORE, 'health');
    if (r.status === 0) return;
    say(r.text);
    throw new E2eError('the mock store is not healthy (its log is above); no journey was run');
  }

  /** Keeps the log and stops what this run started; answers the problems. Never throws. */
  async stop() {
    const problems = [];
    for (const { script, log, kept } of LOGS) {
      if (!this.#started.includes(script) || !existsSync(log)) continue;
      try {
        copyFileSync(log, join(this.#out, kept));
        for (const [, peer] of readFileSync(log, 'utf8').matchAll(/ refused peer (\S+)$/gm)) {
          say(`${kept}: refused a connection from ${peer}, which is not this computer`);
        }
      } catch (e) {
        problems.push(`${kept} could not be kept (${e.code})`);
      }
    }
    for (const script of this.#started.reverse()) {
      try {
        const r = await this.#script(script, 'stop', { cleanup: true });
        if (r.status !== 0) problems.push(`${r.text}; run make mock-store-emulator-down`);
      } catch (e) {
        problems.push(`${e.message}; run make mock-store-emulator-down`);
      }
    }
    if (this.#started.length > 0 && problems.length === 0) say('stopped the mock store and its DNS responder');
    this.#started = [];
    return problems;
  }
}
