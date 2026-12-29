// The mock store of a run with TARGET=emulator: started before the build, checked again before anything is installed,
// stopped at the end. The scripts are those of `make mock-store-emulator-up`; both services listen on all interfaces and
// drop what does not come from this computer. The store's admin interface has a random token for each run, made here,
// where the faults are switched (store-faults.mjs); it goes to the store and nowhere else. A store that is not healthy ends the run with its log.
//
// For the tests: E2E_STORE and E2E_DNS (scripts in place of node.sh and dns.sh), E2E_STORE_PORT, E2E_STORE_CA,
// MOCK_STORE_RUN_DIR.
import { randomBytes } from 'node:crypto';
import { copyFileSync, existsSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { repoRoot } from './fixtures.mjs';
import { E2eError, run, say } from './runner.mjs';
import { StoreFaults } from './store-faults.mjs';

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
STORE_ENV.MOCK_STORE_CONTROL_TOKEN = randomBytes(32).toString('hex');
delete STORE_ENV.MOCK_STORE_ALLOW_NETWORK;

export class MockStore {
  #signal;
  #out;
  /** What this run started, and so has to stop: never a store that ran before. */
  #started = [];
  /** How much of the store's log belongs to the journeys before this one. */
  #logged = 0;
  #faults = new StoreFaults({
    port: Number(STORE_ENV.MOCK_STORE_PORT),
    caFile: env.E2E_STORE_CA ?? join(repoRoot, 'tools/mock-store/pki/ca.pem'),
    token: STORE_ENV.MOCK_STORE_CONTROL_TOKEN,
  });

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

  /**
   * What `runJourneys` does around each journey: the store starts anew (accounts, credits, no fault) and so does the
   * test copy (`renew`, but for the first journey, which finds a new one); the faults a journey asks for are
   * switched; afterwards every fault is cleared, whatever happened, and the journey's part of the log is kept.
   */
  around(target, renew) {
    return {
      before: async (_, index) => {
        this.#logged = this.#log().length;
        await this.#faults.reset();
        if (index > 0) await renew();
      },
      during: (name) => this.#faults.serve(target, name),
      after: async (name) => {
        writeFileSync(join(this.#out, `${name}.store.log`), this.#log().subarray(this.#logged));
        await this.#faults.clear();
      },
    };
  }

  #log() {
    const { log } = LOGS[0];
    return existsSync(log) ? readFileSync(log) : Buffer.alloc(0);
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
