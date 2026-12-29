// The faults of the mock store that a journey asks for, switched from outside the app: the app never learns the token
// of the store's admin interface, only the name of a fault.
//
// A journey (app/integration_test/support/store_faults.dart) writes `<journey>-ask.json`, {"n": 1, "fault": "corrupt-file"},
// into its output folder and waits; `serve` finds it there, asks the store, and answers with the same number. Only the
// faults below can be asked for, and "none", which clears them all.
//
// The target needs `read(file)` and `answer(n, ok)`: the emulator (adb.mjs), or a folder on this computer
// (serve-faults.mjs), as the journeys have it on the host.
import { readFileSync } from 'node:fs';
import { request } from 'node:https';
import { E2eError } from './runner.mjs';

/** What the store is told (tools/mock-store/README.md, "Fault injection"). `reader` is the account that has credits. */
export const FAULTS = {
  // The next request with the account's token is refused as expired; a new token works.
  'expired-token': { fault: 'expired-token', account: 'reader', times: 1 },
  'rate-limit': { fault: 'rate-limit', retryAfterSeconds: 10 },
  slow: { fault: 'slow-response', delayMs: 3000 },
  // Longer than the app waits for an answer (`fetchResponseHeadTimeoutMs`).
  'too-slow': { fault: 'slow-response', delayMs: 20_000 },
  'corrupt-file': { fault: 'corrupt-file', account: 'reader', chapter: 1 },
  'insufficient-credit': { fault: 'insufficient-credit', account: 'reader' },
};

export class StoreFaults {
  #port;
  #caFile;
  #token;
  /** The last request of each journey that was answered. */
  #answered = new Map();

  constructor({ port, caFile, token }) {
    this.#port = port;
    this.#caFile = caFile;
    this.#token = token;
  }

  /** Throws unless the store does it. The message never holds the token. */
  #admin(method, path, status, body) {
    const failed = (why) => new E2eError(`the mock store did not take ${method} ${path}: ${why}`);
    return new Promise((resolve, reject) => {
      const r = request(
        {
          host: '127.0.0.1',
          port: this.#port,
          servername: 'mock-store.golpo.test',
          ca: readFileSync(this.#caFile),
          agent: false,
          method,
          path,
          timeout: 10_000,
          headers: { host: 'mock-store.golpo.test', 'x-control-token': this.#token, ...(body ? { 'content-type': 'application/json' } : {}) },
        },
        (answer) => {
          answer.resume();
          answer.on('end', () => (answer.statusCode === status ? resolve() : reject(failed(`status ${answer.statusCode}`))));
        },
      );
      r.on('timeout', () => r.destroy(new Error('no answer in 10 seconds')));
      r.on('error', (e) => reject(failed(e.code ?? e.message)));
      r.end(body && JSON.stringify(body));
    });
  }

  /** The store as it starts: its accounts, credits and purchases, and no fault. */
  reset() {
    return this.#admin('POST', '/admin/reset', 200);
  }

  clear() {
    return this.#admin('DELETE', '/admin/faults', 200);
  }

  /** Carries out what `journey` asks for, once; nothing when it asks for nothing new. Throws when it could not. */
  async serve(target, journey) {
    let ask;
    try {
      ask = JSON.parse((await target.read(`${journey}-ask.json`))?.toString('utf8') ?? 'null');
    } catch (e) {
      if (!(e instanceof SyntaxError)) throw e;
      return; // Not all of it is there yet.
    }
    if (ask === null || ask.n === this.#answered.get(journey)) return;
    this.#answered.set(journey, ask.n);
    try {
      if (ask.fault === 'none') await this.clear();
      else if (Object.hasOwn(FAULTS, ask.fault)) await this.#admin('POST', '/admin/faults', 201, FAULTS[ask.fault]);
      else throw new E2eError(`no fault is named ${JSON.stringify(ask.fault)}`);
    } catch (e) {
      await target.answer(ask.n, false);
      throw e;
    }
    await target.answer(ask.n, true);
  }
}
