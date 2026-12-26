// What the two signing commands share: sign-apk.mjs (the APKs, task 2.5) and sign-release.mjs (SHA256SUMS and
// provenance.json, task 4.4). Both are started by the owner through a .sh wrapper that turns core dumps off.
//
// The rules that live here:
// - a password or passphrase is typed on a terminal (nothing is shown) or is the first line of standard input; it is never
//   an argument or an environment variable, it lives in one Buffer, and that is overwritten on every way out;
// - the key file is a private file of this user, outside every git working tree, and not marked TEST ONLY;
// - after a failure or a signal the command cleans up before it ends, and an unexpected error is named by its code only.
import { existsSync, lstatSync, realpathSync, statSync } from 'node:fs';
import { homedir } from 'node:os';
import { basename, dirname, join, resolve } from 'node:path';
import { spawnSync } from 'node:child_process';

const MAX_SECRET = 1024;
const PROMPT_ATTEMPTS = 3;
/** A new passphrase shorter than this is a slip: the guide asks for six words. */
const MIN_NEW_SECRET = 16;

/** A refusal or a failure with a text that is safe to print. */
export class SignError extends Error {
  constructor(message, code = 1) {
    super(message);
    this.code = code;
  }
}
export const refuse = (message, code) => {
  throw new SignError(message, code);
};

// ------------------------------------------------------------------------------------------------ arguments

/**
 * `<tag> --option VALUE ... [--<secret>-stdin]` as { tag, <name>..., <secret>Stdin }. `valued` maps an option to its name,
 * `secret` is the word for what is typed (`password`, `passphrase`).
 */
export function parseCommandLine(argv, { valued, required, secret, usage }) {
  const opts = { [`${secret}Stdin`]: false };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === `--${secret}-stdin`) opts[`${secret}Stdin`] = true;
    else if (Object.hasOwn(valued, a)) {
      if (!argv[i + 1]) refuse(`${a} needs a value\n${usage}`, 2);
      opts[valued[a]] = argv[++i];
    } else if (a.startsWith('-')) {
      // the value is never repeated: it may be a password typed by mistake
      const option = a.split('=')[0];
      if (/pass/i.test(option)) refuse(`${option}: a ${secret} is never an argument (other programs can read arguments, and the shell keeps them in its history). If you typed the real ${secret}, change it. Leave the option out and type the ${secret} when asked.`, 2);
      refuse(`unknown option ${option}\n${usage}`, 2);
    } else if (opts.tag === undefined) opts.tag = a;
    else refuse(`one tag only (a second word was given)\n${usage}`, 2);
  }
  if (required.some((name) => !opts[name])) refuse(usage, 2);
  return opts;
}

/** A path as typed, `~/` included (a shell does not expand it everywhere). */
export const path = (text) => resolve(text.startsWith('~/') ? join(homedir(), text.slice(2)) : text);

// ------------------------------------------------------------------------------ refusals that need no secret

/** Is `file` (relative to `root`) in the git index of `root`? */
export const isTracked = (root, file) => spawnSync('git', ['-C', root, 'ls-files', '--error-unmatch', file], { stdio: 'ignore' }).status === 0;

const insideWorkTree = (dir) => spawnSync('git', ['-C', dir, 'rev-parse', '--is-inside-work-tree'], { encoding: 'utf8' }).stdout.trim() === 'true';

/** The file that holds a key: of this user, private, not marked TEST ONLY, outside every git working tree. Its real path. */
export function checkSecretFile(file, what) {
  if (!existsSync(file) || !statSync(file).isFile()) refuse(`the ${what} ${file} is not a file`);
  const real = realpathSync(file);
  const { mode, uid } = statSync(real);
  if (uid !== process.getuid()) refuse(`the ${what} belongs to another user`);
  if (mode & 0o077) refuse(`the ${what} can be read by others (mode ${(mode & 0o777).toString(8)}): chmod 600 it`);
  if (/test[ _.-]*only/i.test(basename(real))) refuse(`the ${what} is marked TEST ONLY; a release is never signed with it`);
  if (insideWorkTree(dirname(real))) refuse(`the ${what} lies inside a git working tree: keep it outside every repository`);
  return real;
}

/** Where a new key file may be made: a name that is free, in a private folder of this user outside every git working tree. */
export function checkNewSecretFile(file, what) {
  const dir = dirname(file);
  if (!existsSync(dir) || !statSync(dir).isDirectory()) refuse(`the folder ${dir} for the ${what} does not exist`);
  if (lstatSync(file, { throwIfNoEntry: false })) refuse(`${file} exists already: a key file is never overwritten`);
  const real = realpathSync(dir);
  const { mode, uid } = statSync(real);
  if (uid !== process.getuid()) refuse(`the folder ${dir} for the ${what} belongs to another user`);
  if (mode & 0o077) refuse(`the folder ${dir} for the ${what} is open to others (mode ${(mode & 0o777).toString(8)}): chmod 700 it`);
  if (insideWorkTree(real)) refuse(`the folder ${dir} lies inside a git working tree: keep the ${what} outside every repository`);
  return join(real, basename(file));
}

/** The secret comes from a terminal or, when asked for, from a pipe; never the other way round. */
export function checkSecretSource(fromStdin, secret) {
  if (fromStdin ? process.stdin.isTTY : !process.stdin.isTTY) {
    refuse(fromStdin ? `--${secret}-stdin on a terminal would show the ${secret}: leave the option out` : `no terminal to ask for the ${secret} on (a calling script gives it with --${secret}-stdin)`, 2);
  }
}

// ---------------------------------------------------------------------------------------------- the secret

/**
 * Reads one line of bytes into a fresh buffer that ends with a newline. With `raw` the input is a terminal: it goes into
 * raw mode (keys, no echo) BEFORE the prompt appears, so that not even the first key is shown. `prompt` is written to
 * `output`. `more`: another line is read after this one, so what a pipe already delivered of it is kept.
 */
function readSecret(input, { raw, prompt, output = process.stdout, secret: word, nothing = 'nothing was signed', more = false }) {
  return new Promise((resolvePromise, reject) => {
    const typed = Buffer.alloc(MAX_SECRET);
    let length = 0;
    const finish = (error) => {
      input.off('data', onData);
      input.off('end', onEnd);
      if (raw) {
        input.setRawMode(false);
        output.write('\n');
      }
      input.pause();
      input.unref?.();
      if (error) {
        typed.fill(0);
        reject(error);
        return;
      }
      const secret = Buffer.alloc(length + 1);
      typed.copy(secret, 0, 0, length);
      secret[length] = 0x0a;
      typed.fill(0);
      resolvePromise(secret);
    };
    const onData = (chunk) => {
      for (const [i, byte] of chunk.entries()) {
        if (byte === 0x0a || byte === 0x0d) {
          const rest = more && !raw && Buffer.from(chunk.subarray(i + 1));
          chunk.fill(0);
          finish(length === 0 ? new SignError(`no ${word} was given`) : null);
          if (rest?.length) input.unshift(rest); // after finish: while this function listens, it would get it back at once
          return;
        }
        if (raw && (byte === 0x03 || byte === 0x04)) {
          chunk.fill(0);
          finish(new SignError(`stopped at the ${word}; ${nothing}`, 130));
          return;
        }
        if (raw && (byte === 0x7f || byte === 0x08)) {
          // one character back: a UTF-8 character is its first byte and the 10xxxxxx bytes after it
          while (length > 0 && (typed[--length] & 0xc0) === 0x80);
        } else if (raw && byte === 0x15) length = 0; // ctrl-U: the whole line
        else if (length === MAX_SECRET) {
          chunk.fill(0);
          finish(new SignError(`the ${word} is longer than ${MAX_SECRET} bytes`));
          return;
        } else typed[length++] = byte;
      }
      chunk.fill(0);
    };
    const onEnd = () => finish(length === 0 ? new SignError(`no ${word} was given`) : null);
    input.on('data', onData);
    input.on('end', onEnd);
    if (raw) input.setRawMode(true);
    if (prompt) output.write(raw ? prompt : `${prompt}\n`);
    input.ref?.();
    input.resume();
  });
}

/**
 * Asks for the secret and hands it (a newline at its end) to `open`, which returns null when it is wrong: on a terminal
 * three attempts, from standard input one. Returns what `open` returned; the secret stays in `state.secret`. The prompt
 * goes to `output`; one that comes with an `output` of its own is written for a calling script as well.
 */
export async function withSecret(state, { fromStdin, secret, prompt, wrong, say, output }, open) {
  for (let attempt = 1; ; attempt++) {
    state.secret = await readSecret(process.stdin, { raw: !fromStdin, secret, output, prompt: fromStdin && !output ? undefined : prompt });
    const opened = await open(state.secret);
    if (opened) return opened;
    state.secret.fill(0);
    if (fromStdin || attempt === PROMPT_ATTEMPTS) refuse(wrong);
    say(`the ${secret} is wrong, once more`);
  }
}

/**
 * Asks for a NEW secret, twice, and leaves it (a newline at its end) in `state.secret`. On a terminal three attempts to
 * type the same twice; from standard input, where the two are two lines, one.
 */
export async function askNewSecret(state, { fromStdin, secret, prompt, again, nothing, output, say }) {
  for (let attempt = 1; ; attempt++) {
    const ask = (text, more) => readSecret(process.stdin, { raw: !fromStdin, secret, prompt: text, nothing, output, more });
    state.secret = await ask(prompt, true);
    const short = state.secret.length - 1 < MIN_NEW_SECRET;
    if (!short) {
      state.repeated = await ask(again, false);
      const same = state.repeated.equals(state.secret);
      state.repeated.fill(0);
      if (same) return;
    }
    state.secret.fill(0);
    const problem = short ? `the ${secret} is shorter than ${MIN_NEW_SECRET} characters` : `the two ${secret}s are different`;
    if (fromStdin || attempt === PROMPT_ATTEMPTS) refuse(`${problem}; ${nothing}`);
    say(`${problem}, once more from the start`);
  }
}

// ------------------------------------------------------------------------------------------------- the run

/** Lets a signal that arrived during a synchronous step be handled before the next one. */
export const signalPoint = async () => {
  for (let i = 0; i < 2; i++) await new Promise((r) => setImmediate(r));
};

/**
 * Runs a signing command and returns its exit code: what `run(say)` throws is printed (an unexpected error by its code
 * only: its text could hold anything), and `cleanup` runs and `state.secret` is overwritten on every way out, signals
 * included (exit 128+n). `started()` says whether there was anything to leave behind.
 */
export async function runSigningCommand({ name, nothingLeft, state, started, cleanup, run }) {
  const cleanUp = () => {
    state.secret?.fill(0);
    state.repeated?.fill(0);
    cleanup();
  };
  process.on('exit', cleanUp);
  for (const [signal, number] of [['SIGINT', 2], ['SIGTERM', 15], ['SIGHUP', 1]]) {
    process.on(signal, () => {
      cleanUp();
      try {
        process.stderr.write(`${name}: stopped (${signal}); ${nothingLeft}\n`);
      } finally {
        process.exit(128 + number);
      }
    });
  }
  try {
    await run((text) => process.stdout.write(`${name}: ${text}\n`));
    return 0;
  } catch (e) {
    process.stderr.write(e instanceof SignError ? `${name}: ${e.message}\n` : `${name}: unexpected failure (${e?.code ?? e?.name ?? 'error'})\n`);
    if (started()) process.stderr.write(`${name}: ${nothingLeft}\n`);
    return e instanceof SignError ? e.code : 1;
  } finally {
    cleanUp();
  }
}
