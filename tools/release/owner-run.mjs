// What the two commands that change the releases repository share: `make release-publish` (add-open-distribution task 4.9) and
// `make release-withdraw` (task 4.11). Only the owner runs them, on the owner's Mac, at a terminal.
//
// THE REFUSALS. Each needs no secret, and a command makes all of them before it asks for one:
//   checkAccount    the GitHub account of this Mac is not the owner's
//   checkTerminal   input or output is not a terminal
//   confirmTag      the tag was not typed
// THE TOKEN. askToken asks for it on the terminal and shows nothing. It is never looked for: not in a variable, not in a file,
// not in a keychain, and never the login of `gh`, which reaches every repository of the account. Only a fine-grained token is
// taken; the kinds that `gh` and the classic settings page make are refused by their first letters. checkTokenOwner then asks
// GitHub whose it is. The typed bytes are overwritten; the text in the header of the requests cannot be, and is gone when the
// process ends.
//
// WHAT THIS CANNOT DO. Whoever controls the owner's unlocked Mac can answer all of this (design D5). The refusals stop a
// mistake, another person's account and a program without a terminal.
import { spawn, spawnSync } from 'node:child_process';
import { createInterface } from 'node:readline';
import { AltstoreError, RELEASES_REPOSITORY } from './altstore.mjs';
import { AssetError } from './assets.mjs';
import { AttestationError } from './attest.mjs';
import { plain } from './no-binaries.mjs';
import { ProvenanceError } from './provenance.mjs';
import { ApiError } from './releases-api.mjs';
import { SignError, refuse, signalPoint, withSecret } from './signing-command.mjs';

/** The account that owns the releases repository. */
export const OWNER = RELEASES_REPOSITORY.split('/')[0];
const TOKEN = /^github_pat_[A-Za-z0-9_]{20,240}$/;

const sameAccount = (a, b) => typeof a === 'string' && a.toLowerCase() === b.toLowerCase();

// ------------------------------------------------------------------------------------------------------- the refusals

/** The NAME of the account that `gh` is set to on this Mac, from its settings: no request, and no token is asked for. */
export function accountOfThisMac({ env = process.env } = {}) {
  const r = spawnSync('gh', ['config', 'get', '-h', 'github.com', 'user'], { encoding: 'utf8', env, timeout: 20_000 });
  return r.status === 0 && r.stdout.trim() ? r.stdout.trim() : null;
}

export function checkAccount(account) {
  if (account === null) refuse(`the GitHub account of this Mac is not known (\`gh config get -h github.com user\` names none). Only ${OWNER} may run this: sign in to gh with that account first`);
  if (!sameAccount(account, OWNER)) refuse(`the GitHub account of this Mac is ${plain(account, 40)}. Only ${OWNER} may run this`);
}

export function checkTerminal(io) {
  if (!io.isTerminal) refuse('this needs the owner at a terminal (input and output both a terminal)', 2);
}

export async function confirmTag(io, tag, what) {
  const answer = await io.ask(`Type the tag (${tag}) to ${what}, anything else stops: `);
  if (String(answer).trim() !== tag) refuse('the tag was not typed');
}

/** The real terminal. Tests put their own in its place. */
export const terminal = () => ({
  isTerminal: Boolean(process.stdin.isTTY && process.stdout.isTTY),
  write: (text) => process.stdout.write(text),
  /** A question whose answer is shown. Ctrl-C and ctrl-D stop the run. */
  ask: (question) => new Promise((resolve, reject) => {
    const lines = createInterface({ input: process.stdin, output: process.stdout });
    lines.on('SIGINT', () => lines.close());
    lines.on('close', () => reject(new SignError('stopped at a question', 130)));
    lines.question(question, (answer) => {
      resolve(answer);
      lines.close();
    });
  }),
  askToken: async () => {
    const state = { secret: null };
    try {
      return await withSecret(state, {
        fromStdin: false, secret: 'token', prompt: `Token for ${RELEASES_REPOSITORY} (nothing is shown while you paste it): `,
        wrong: 'this is not a fine-grained GitHub token (it begins with github_pat_). The login of gh and a classic token reach every repository of the account and are not taken',
        say: (text) => process.stdout.write(`${text}\n`),
      }, (typed) => {
        const text = typed.subarray(0, -1).toString('latin1');
        return TOKEN.test(text) ? text : null;
      });
    } finally {
      state.secret?.fill(0);
    }
  },
});

// ------------------------------------------------------------------------------------------------- first use of the token

/** Refuses a token of somebody else and a releases repository that is not as expected. Returns the default branch. */
export async function checkTokenOwner(api) {
  const user = await api.user();
  if (!sameAccount(user?.login, OWNER)) refuse(`the token belongs to ${plain(user?.login ?? 'nobody', 40)}, not to ${OWNER}`);
  const repo = await api.repository();
  if (repo?.full_name !== RELEASES_REPOSITORY) refuse(`GitHub answered for ${plain(repo?.full_name ?? 'nothing', 80)}, not for ${RELEASES_REPOSITORY}`);
  if (repo.private !== false) refuse(`${RELEASES_REPOSITORY} is not public: nobody could download a release`);
  if (repo.archived) refuse(`${RELEASES_REPOSITORY} is archived`);
  if (!/^[A-Za-z0-9_-][A-Za-z0-9._-]*$/.test(repo.default_branch ?? '')) refuse(`the default branch of ${RELEASES_REPOSITORY} has a name this cannot use`);
  return repo.default_branch;
}

// --------------------------------------------------------------------------------------------------------------- the run

/** Errors whose text was written here and is safe to print. Any other is named by its code only. */
const KNOWN = [SignError, ApiError, AssetError, AltstoreError, AttestationError, ProvenanceError];
export const reason = (error) => (KNOWN.some((k) => error instanceof k) ? error.message : `unexpected failure (${error?.code ?? error?.name ?? 'error'})`);

/** Asks `check` again for a while, because GitHub shows a change a little later. Returns the problems that stay. */
export async function settled(check, wait) {
  for (let n = 1; ; n++) {
    let problems;
    try {
      problems = await check();
    } catch (error) {
      problems = [reason(error)];
    }
    if (problems.length === 0 || n === 6) return problems;
    await wait(n * 1500);
  }
}

/** What a run watches: a signal that arrived, the requests to end then, and the command that is running. */
export function createStop() {
  const controller = new AbortController();
  const stop = { by: null, child: null, signal: controller.signal };
  stop.request = (by) => {
    stop.by ??= by;
    controller.abort();
    // ctrl-C reaches a child from the terminal by itself
    if (by !== 'SIGINT') stop.child?.kill(by);
  };
  /** Ends the run at a place where that is safe. */
  stop.point = async () => {
    await signalPoint();
    if (stop.by) refuse(`stopped (${stop.by})`, 130);
  };
  return stop;
}

/** Starts one of the signing commands with this terminal as its own: it asks for its password itself. */
export function startStep(stop, script, args) {
  return new Promise((resolve) => {
    stop.child = spawn('bash', [script, ...args], { stdio: 'inherit' });
    const done = (code) => {
      stop.child = null;
      resolve(code);
    };
    stop.child.on('error', () => done(1));
    stop.child.on('close', (code) => done(code ?? 1));
  });
}

/** Runs `run(stop)` and returns the exit code. A signal does not end the process: the run undoes what it did, then ends. */
export async function runOwnerCommand(name, run) {
  const stop = createStop();
  // a terminal that was closed must not end a run that still has to undo something
  for (const out of [process.stdout, process.stderr]) out.on('error', () => {});
  for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP']) process.on(signal, () => stop.request(signal));
  try {
    await run(stop);
    return 0;
  } catch (error) {
    // the parts from outside went through plain() where they entered; this is the second net
    process.stderr.write(`${name}: ${reason(error).replace(/[^\x20-\x7e\n]/g, '?')}\n`);
    return stop.by ? 130 : error instanceof SignError ? error.code : 1;
  }
}
