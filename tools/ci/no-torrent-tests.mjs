// Guard for the hosted CI workflows (bootstrap-foundation 7.23, owner rule of 2026-12-26):
//
//   No test that has to do with BitTorrent, torrent links or debrid providers runs on ANY hosted CI
//   service; all of them run locally. A failure that happens only on Linux does not matter.
//
// The guard works by an ALLOWLIST, not by searching for words. It reads every workflow under
// .github/workflows and every local action under .github/actions, breaks each `run` step into its
// commands (through sh -c, runuser, env, cd, for loops and command substitutions) and requires each
// project command to be on the list in COMMANDS below, each entry with its reason. An unknown command,
// a reusable workflow or a third-party action that is not on the list fails. For the allowed commands
// that run tests the guard also reads the files they run and fails when one mentions torrents, magnet
// links or debrid providers (the SDK unit tests may do so only when the workflow leaves exactly those
// files out).
//
// Dependency-free: a small YAML reader for the subset workflows use. It refuses (fails closed) any
// syntax it does not know: anchors, aliases, tags, flow mappings, multi-line plain scalars.
//
// ONE JOB IS NOT READ COMMAND BY COMMAND: `prerelease` (bootstrap-foundation 7.32), the only one that may write to the
// repository. It is allowed only word for word as in tools/ci/prerelease-job.yml, as the end of ci.yml
// (withoutPrereleaseJob); with one character changed it is judged like any other job, and refused.
//
// Usage: node tools/ci/no-torrent-tests.mjs [repository root]   (exit 1 and the reasons on a violation)
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { isDeepStrictEqual } from 'node:util';

export const OWNER_RULE =
  'Owner rule (2026-12-26): no test that has to do with BitTorrent, torrent links or debrid providers runs on any hosted CI service; all of them run locally.';

/** What no test file run on a hosted service may mention (case-insensitive). */
export const FORBIDDEN_WORDS = /torrent|magnet:|btih|debrid|torbox|premiumize|offcloud/i;

// ---------------------------------------------------------------------------------------------
// YAML subset
// ---------------------------------------------------------------------------------------------
class YamlError extends Error {}

function stripComment(s) {
  let q = null;
  for (let k = 0; k < s.length; k++) {
    const c = s[k];
    if (q === '"') {
      if (c === '\\') k++;
      else if (c === '"') q = null;
    } else if (q === "'") {
      if (c === "'") {
        if (s[k + 1] === "'") k++;
        else q = null;
      }
    } else if (c === '"' || c === "'") {
      if (k === 0 || /[\s[,:]/.test(s[k - 1])) q = c;
    } else if (c === '#' && (k === 0 || s[k - 1] === ' ')) {
      return s.slice(0, k);
    }
  }
  return s;
}

function scalar(raw, line) {
  const s = raw.trim();
  if (s === '' || s === '~') return '';
  if (s.startsWith('"')) {
    if (!s.endsWith('"') || s.length < 2) throw new YamlError(`line ${line}: unterminated string`);
    return s.slice(1, -1).replace(/\\(["\\nt/])/g, (_, c) => ({ n: '\n', t: '\t' })[c] ?? c);
  }
  if (s.startsWith("'")) {
    if (!s.endsWith("'") || s.length < 2) throw new YamlError(`line ${line}: unterminated string`);
    return s.slice(1, -1).replace(/''/g, "'");
  }
  if (s.startsWith('[')) {
    if (!s.endsWith(']')) throw new YamlError(`line ${line}: unsupported flow sequence`);
    const inner = s.slice(1, -1).trim();
    if (inner === '') return [];
    return inner.split(',').map((x) => {
      const v = x.trim();
      if (/[[\]{}&*!|>]/.test(v[0] ?? '') ) throw new YamlError(`line ${line}: unsupported flow item`);
      return scalar(v, line);
    });
  }
  if (/^[{&*!|>%@`]/.test(s) || s.startsWith('<<')) throw new YamlError(`line ${line}: unsupported YAML syntax: ${s.slice(0, 20)}`);
  return s;
}

export function parseYaml(text) {
  const L = text.replace(/^---\s*\n/, '').split(/\r?\n/);
  for (let n = 0; n < L.length; n++) if (/^ *\t/.test(L[n])) throw new YamlError(`line ${n + 1}: tab in indentation`);
  if ((text.match(/^---\s*$/gm) ?? []).length > 1 || /^\.\.\.\s*$/m.test(text)) throw new YamlError('several YAML documents are not supported');
  let i = 0;
  const indentOf = (s) => s.match(/^ */)[0].length;
  const blank = (s) => /^\s*(#.*)?$/.test(s);
  const skip = () => {
    while (i < L.length && blank(L[i])) i++;
  };
  const KEY = /^("[^"]*"|'[^']*'|[A-Za-z0-9_.$/{}-][^:]*?)\s*:(?:\s+(.*))?$/;

  function below(ind) {
    skip();
    if (i < L.length) {
      const k = indentOf(L[i]);
      const t = L[i].trim();
      if (k > ind || (k === ind && (t === '-' || t.startsWith('- ')))) return node(k);
    }
    return '';
  }

  function node(ind) {
    skip();
    if (i >= L.length || indentOf(L[i]) < ind) return '';
    const t = L[i].trim();
    return t === '-' || t.startsWith('- ') ? seq(indentOf(L[i])) : map(indentOf(L[i]));
  }

  function map(ind) {
    const out = {};
    for (;;) {
      skip();
      if (i >= L.length || indentOf(L[i]) < ind) break;
      if (indentOf(L[i]) > ind) throw new YamlError(`line ${i + 1}: unexpected indentation`);
      const content = stripComment(L[i]).trim();
      if (content === '-' || content.startsWith('- ')) break;
      const m = KEY.exec(content);
      if (!m) throw new YamlError(`line ${i + 1}: cannot read: ${content.slice(0, 40)}`);
      const key = scalar(m[1], i + 1);
      if (Object.hasOwn(out, key)) throw new YamlError(`line ${i + 1}: duplicate key ${key}`);
      const rest = (m[2] ?? '').trim();
      const at = i + 1;
      if (rest === '') {
        i++;
        out[key] = below(ind);
      } else if (/^[|>][+-]?\d*$/.test(rest)) {
        i++;
        const lines = [];
        let bi = -1;
        while (i < L.length && (L[i].trim() === '' || indentOf(L[i]) > ind)) {
          if (L[i].trim() !== '' && bi < 0) bi = indentOf(L[i]);
          lines.push(L[i].trim() === '' ? '' : L[i].slice(bi));
          i++;
        }
        out[key] = lines.join(rest[0] === '|' ? '\n' : ' ');
      } else {
        out[key] = scalar(rest, at);
        i++;
      }
    }
    return out;
  }

  function seq(ind) {
    const out = [];
    for (;;) {
      skip();
      if (i >= L.length || indentOf(L[i]) !== ind) {
        if (i < L.length && indentOf(L[i]) > ind) throw new YamlError(`line ${i + 1}: unexpected indentation`);
        break;
      }
      const t = L[i].trim();
      if (t !== '-' && !t.startsWith('- ')) break;
      const after = L[i].slice(ind + 1);
      const content = stripComment(after).trim();
      const off = ind + 1 + (after.length - after.trimStart().length);
      if (content === '') {
        i++;
        out.push(below(ind));
      } else if (KEY.test(content)) {
        L[i] = ' '.repeat(off) + after.trimStart();
        out.push(map(off));
      } else {
        out.push(scalar(content, i + 1));
        i++;
      }
    }
    return out;
  }

  skip();
  const first = i < L.length ? indentOf(L[i]) : 0;
  const result = node(first);
  skip();
  if (i < L.length) throw new YamlError(`line ${i + 1}: cannot read the rest of the file`);
  return result;
}

// ---------------------------------------------------------------------------------------------
// The one job that may write
// ---------------------------------------------------------------------------------------------
export const PRERELEASE_WORKFLOW = '.github/workflows/ci.yml';
export const PRERELEASE_FILE = 'tools/ci/prerelease-job.yml';
/** The approved text, always the one beside this file, whatever repository is looked at. */
export const PRERELEASE_JOB = readFileSync(join(dirname(fileURLToPath(import.meta.url)), 'prerelease-job.yml'), 'utf8');

/**
 * The workflow without the job `prerelease`, or null when it does not hold exactly the approved one. The job must be the end of
 * the file, so that nothing can be added to it, and must be read as that job, so that it is not a part of something else.
 */
export function withoutPrereleaseJob(file, text) {
  if (file !== PRERELEASE_WORKFLOW || !text.endsWith(`\n${PRERELEASE_JOB}`)) return null;
  try {
    if (!isDeepStrictEqual(parseYaml(text).jobs?.prerelease, parseYaml(`jobs:\n${PRERELEASE_JOB}`).jobs.prerelease)) return null;
  } catch {
    return null;
  }
  return text.slice(0, -PRERELEASE_JOB.length);
}

/** The variables ci.yml may set for all jobs. The job `prerelease` gets them too, and one like BASH_ENV would run code in it. */
const WORKFLOW_ENV = ['GOLPO_IN_CONTAINER', 'LANG', 'LC_ALL', 'FLUTTER_ROOT', 'PUB_CACHE', 'NPM_CONFIG_CACHE', 'NPM_CONFIG_UPDATE_NOTIFIER', 'NPM_CONFIG_FUND', 'DART_SUPPRESS_ANALYTICS', 'FLUTTER_SUPPRESS_ANALYTICS'];

// ---------------------------------------------------------------------------------------------
// Shell reader
// ---------------------------------------------------------------------------------------------
class ShellError extends Error {}

/**
 * Breaks a script into simple commands: [{ argv: string[], assigns: {K: V}, loops: {var: [values]} }].
 * Command substitutions are read too (their commands come out as well). Anything that could hide a
 * command (here-documents, eval-like constructs, unbalanced quotes) throws.
 */
export function shellCommands(script) {
  const out = [];
  readScript(script, out, {}, false);
  return out;
}

function readScript(src, out, loops0, sub) {
  const loops = { ...loops0 };
  const s = src.replace(/\\\n/g, ' ');
  let words = [];
  let word = null;
  const flush = () => {
    if (word !== null) {
      words.push(word);
      word = null;
    }
  };
  const endCommand = () => {
    flush();
    if (words.length) emit(words);
    words = [];
  };
  function emit(ws) {
    let w = ws.slice();
    // for-loop header: `for d in a b c` ends the command; the body follows after `do`.
    if (w[0] === 'for') {
      if (w[2] !== 'in' || w.length < 3) throw new ShellError('cannot read the for loop');
      loops[w[1]] = w.slice(3);
      return;
    }
    while (['do', 'then', 'else', 'if', 'while', 'until', '!', '{', '}'].includes(w[0])) {
      if (['while', 'until'].includes(w[0])) throw new ShellError(`unsupported shell keyword: ${w[0]}`);
      w = w.slice(1);
    }
    if (w.length && ['done', 'fi', 'esac'].includes(w[0])) return;
    if (!w.length && !words.some((x) => /^[A-Za-z_][A-Za-z0-9_]*=/.test(x))) return;
    const assigns = {};
    while (w.length && /^[A-Za-z_][A-Za-z0-9_]*=/.test(w[0])) {
      const k = w[0].slice(0, w[0].indexOf('='));
      assigns[k] = w[0].slice(w[0].indexOf('=') + 1);
      w = w.slice(1);
    }
    out.push({ argv: w, assigns, loops: { ...loops }, sub });
  }
  for (let p = 0; p < s.length; p++) {
    const c = s[p];
    if (c === '\\') {
      word = (word ?? '') + (s[p + 1] ?? '');
      p++;
    } else if (c === "'") {
      const e = s.indexOf("'", p + 1);
      if (e < 0) throw new ShellError('unbalanced quote');
      word = (word ?? '') + s.slice(p + 1, e);
      p = e;
    } else if (c === '"') {
      let q = p + 1;
      let buf = '';
      for (; q < s.length && s[q] !== '"'; q++) {
        if (s[q] === '\\' && '"\\$`'.includes(s[q + 1])) {
          buf += s[q + 1];
          q++;
        } else if (s[q] === '$' && s[q + 1] === '(') {
          const e = matchParen(s, q + 1);
          readScript(s.slice(q + 2, e), out, loops, true);
          buf += '$(…)';
          q = e;
        } else if (s[q] === '`') {
          const e = s.indexOf('`', q + 1);
          if (e < 0) throw new ShellError('unbalanced backquote');
          readScript(s.slice(q + 1, e), out, loops, true);
          buf += '$(…)';
          q = e;
        } else buf += s[q];
      }
      if (q >= s.length) throw new ShellError('unbalanced quote');
      word = (word ?? '') + buf;
      p = q;
    } else if (c === '$' && s[p + 1] === '(') {
      const e = matchParen(s, p + 1);
      readScript(s.slice(p + 2, e), out, loops, true);
      word = (word ?? '') + '$(…)';
      p = e;
    } else if (c === '`') {
      const e = s.indexOf('`', p + 1);
      if (e < 0) throw new ShellError('unbalanced backquote');
      readScript(s.slice(p + 1, e), out, loops, true);
      word = (word ?? '') + '$(…)';
      p = e;
    } else if (c === '<' && s[p + 1] === '<') {
      throw new ShellError('here-documents are not supported');
    } else if (c === '#' && word === null) {
      while (p < s.length && s[p] !== '\n') p++;
      endCommand();
    } else if (c === '\n' || c === ';' || c === '|' || c === '&' || c === '(' || c === ')') {
      // `2>&1` and `&>`: an ampersand next to a redirection is not a separator.
      if (c === '&' && (word !== null && /[0-9]?>$/.test(word) || s[p + 1] === '>')) {
        word = (word ?? '') + c;
        continue;
      }
      if ((c === '|' || c === '&') && s[p + 1] === c) p++;
      endCommand();
    } else if (c === '>' || c === '<') {
      // A redirection: drop the operator and its target word.
      let q = p + 1;
      if (s[q] === '>') q++;
      if (s[q] === '&') q++;
      while (s[q] === ' ') q++;
      let target = '';
      while (q < s.length && !/[\s;|&()]/.test(s[q])) {
        if (s[q] === '"' || s[q] === "'") {
          const e = s.indexOf(s[q], q + 1);
          if (e < 0) throw new ShellError('unbalanced quote');
          target += s.slice(q + 1, e);
          q = e + 1;
        } else target += s[q++];
      }
      if (word !== null && /^[0-9]$/.test(word)) word = null;
      p = q - 1;
    } else if (/\s/.test(c)) {
      flush();
    } else {
      word = (word ?? '') + c;
    }
  }
  endCommand();
}

function matchParen(s, open) {
  let depth = 0;
  for (let k = open; k < s.length; k++) {
    if (s[k] === "'") {
      const e = s.indexOf("'", k + 1);
      if (e < 0) break;
      k = e;
    } else if (s[k] === '(') depth++;
    else if (s[k] === ')' && --depth === 0) return k;
  }
  throw new ShellError('unbalanced parenthesis');
}

// ---------------------------------------------------------------------------------------------
// The allowlist
// ---------------------------------------------------------------------------------------------
const CHECK_STEPS_OK = new Set(['format', 'analyze', 'trace']);
const SDK_DIR = 'packages/plugin_sdk';
const APT_PACKAGES = new Set(['ca-certificates', 'git', 'chromium', 'fonts-liberation', 'openssl']);

/** `npm run` scripts of the SDK that a workflow may run, with the reason each is safe. */
export const SDK_SCRIPTS = {
  lint: 'eslint only: no test runs',
  typecheck: 'tsc --noEmit: no test runs',
  'check:psl': 'compares a generated snapshot file',
  'check:engine': 'compares the provenance of the sandbox engine snapshot',
  'test:walkthrough': 'scaffolds a sample plugin from templates/ and runs it on the SDK harness; the templates are scanned by content',
  'test:tutorial': 'the tutorial commands on a scaffolded template; the templates are scanned by content',
  'check:package': 'offline check of the packed npm package',
  'docs:build': 'builds the static plugin documentation',
  'check:docs': 'documentation checks; the sample code blocks in docs/plugins are scanned by content',
};

/** The `npm --prefix tools/mock-store test` suite: scanned by content (test/ must not mention the words). */
const MOCK_STORE_DIR = 'tools/mock-store';

/**
 * Every command a hosted workflow may run. `root: true` means plumbing that may run as root; all
 * others must run as the non-root user. `reason` is documented in docs/ci.md.
 */
export const COMMANDS = [
  { id: 'apt-get', root: true, reason: 'installs the container packages from a short list (git, ca-certificates, chromium, fonts-liberation, openssl)' },
  { id: 'mkdir', root: true, reason: 'creates the log folder' },
  { id: 'chown', root: true, reason: 'hands the checkout to the non-root user' },
  { id: 'tee', root: true, reason: 'copies output to a log file' },
  { id: 'echo', root: true, reason: 'prints a line' },
  { id: 'sed', root: true, reason: 'text filter on output' },
  { id: 'tr', root: true, reason: 'text filter on output' },
  { id: 'sort', root: true, reason: 'text filter on output' },
  { id: 'grep', root: true, reason: 'text filter (reads files, runs nothing)' },
  { id: 'cd', root: true, reason: 'changes the folder for the commands after it' },
  { id: 'runuser', root: true, reason: 'drops to the non-root user `golpo`; the command after it is checked' },
  { id: 'env', root: true, reason: 'sets variables for the command after it, which is checked' },
  { id: 'sh -c', root: true, reason: 'the script in it is read command by command' },
  { id: 'curl', root: true, reason: 'health check of the mock store on this machine (mock-store.golpo.test, localhost or 127.0.0.1 only)' },
  { id: 'sh tools/ci/install-toolchain.sh', root: true, reason: 'installs the pinned Flutter and Node; the script is scanned for test commands' },
  { id: 'sh tools/ci/install-android.sh', root: true, reason: 'installs the JDK and the pinned Android SDK and NDK for the APK build; the script is scanned for test commands' },
  { id: 'sh tools/ci/prepare.sh', reason: 'resolves dependencies (flutter pub get, npm ci); the script and every npm lifecycle script are checked' },
  { id: 'sh tools/ci/warm-npm-cache.sh', reason: 'fills the npm cache with the SDK dependencies; the script is scanned for test commands' },
  { id: 'make check', reason: 'only with GOLPO_CHECK_STEPS set to a subset of format, analyze, trace (no test, no bdd step)' },
  { id: 'make mock-store-node', reason: 'starts the mock store (a plain Node server) for its health check; the Makefile recipe is checked' },
  { id: 'make mock-store-node-stop', reason: 'stops it; the Makefile recipe is checked' },
  { id: 'make mock-store-conformance', reason: 'conformance of the mock store reference plugin against the live mock store; the recipe and tools/mock-store, plugins/org.golpo.mockstore are scanned by content' },
  { id: 'make build-android-open-test', reason: 'compiles the test APK of the open edition and looks at the finished file (bootstrap-foundation 7.31); it starts nothing of the app. The recipe is checked, and its scripts may name no test command and may start Flutter only as `build apk`' },
  { id: 'npm ci', reason: 'installs locked dependencies; the lifecycle scripts of every package are checked' },
  { id: 'npm run (SDK)', reason: `only these SDK scripts: ${Object.keys(SDK_SCRIPTS).join(', ')}; each is expanded to its commands (tsc, eslint, node scripts/*.mjs) and the scripts are scanned` },
  { id: 'npm test (tools/mock-store)', reason: 'the mock store service contract tests; tools/mock-store/test is scanned by content' },
  { id: 'npx tsc', reason: 'compiles the SDK (no test runs)' },
  { id: 'npx vitest run (SDK, with exclusions)', reason: 'the SDK unit tests, only without the files the workflow leaves out by content (grep -rliE) and only when no other test file mentions the words' },
  { id: 'node bin/golpo-plugin.js docs', reason: 'prints the packaged documentation (docs, docs --sources); other golpo-plugin commands (test, conformance) are refused' },
  { id: 'node tools/ci/whats-new.mjs output', reason: 'checks the text for the people who use the app and writes it to a file (bootstrap-foundation 7.32); it starts git only, and the script and every file it imports are scanned for test commands' },
];

/** The shell scripts behind `make build-android-open-test`; one of them starting another script fails until it is listed here. */
export const APK_SCRIPTS = ['tools/android/build-test.sh', 'tools/android/build.sh', 'tools/android/env.sh', 'tools/lib/flavour.sh', 'tools/lib/toolchain.sh'];

const PINNED_ACTIONS = {
  'actions/checkout': 'checks out the repository (token not persisted)',
  'actions/upload-artifact': 'uploads logs, and the test APK of the job `apk`',
  'actions/cache/restore': 'restores the toolchain and dependency caches',
  'actions/cache/save': 'saves the caches',
};
const STEP_KEYS = ['name', 'uses', 'with', 'run', 'env', 'if', 'shell', 'id', 'continue-on-error', 'timeout-minutes'];
const WITH_KEYS = ['fetch-depth', 'persist-credentials', 'name', 'path', 'if-no-files-found', 'retention-days', 'key', 'restore-keys', 'packages', 'dependencies', 'android'];


const here = dirname(fileURLToPath(import.meta.url));

function lifecycleViolations(root, dir) {
  const out = [];
  const pj = join(root, dir, 'package.json');
  if (!existsSync(pj)) return [`npm ci in ${dir}: no package.json`];
  let scripts = {};
  try {
    scripts = JSON.parse(readFileSync(pj, 'utf8')).scripts ?? {};
  } catch {
    return [`${dir}/package.json is not readable`];
  }
  for (const hook of ['preinstall', 'install', 'postinstall', 'prepublish', 'preprepare', 'prepare', 'postprepare']) {
    const cmd = scripts[hook];
    if (cmd === undefined) continue;
    if (!/^(npm run build|tsc( -p [\w./-]+)?|node-gyp rebuild|esbuild.*)$/.test(cmd.trim()) || FORBIDDEN_WORDS.test(cmd)) {
      out.push(`npm ci in ${dir} runs the "${hook}" script "${cmd}", which is not on the list of build-only lifecycle commands`);
    }
  }
  return out;
}

function listFiles(dir, skipDirs = ['node_modules', '.git', 'build', 'dist', '.dart_tool']) {
  if (!existsSync(dir)) return [];
  const out = [];
  for (const name of readdirSync(dir)) {
    if (skipDirs.includes(name)) continue;
    const p = join(dir, name);
    // Local git worktrees (git-ignored, never on a CI checkout) are other copies of this repository.
    if (p.endsWith(join('.claude', 'worktrees'))) continue;
    const st = statSync(p);
    if (st.isDirectory()) for (const file of listFiles(p, skipDirs)) out.push(file);
    else out.push(p);
  }
  return out;
}

function mentions(file, re = FORBIDDEN_WORDS) {
  try {
    return re.test(readFileSync(file, 'utf8'));
  } catch {
    return false;
  }
}

function stripShellComments(text) {
  return text.split('\n').filter((l) => !/^\s*#/.test(l)).join('\n');
}

// ---------------------------------------------------------------------------------------------
// The checker
// ---------------------------------------------------------------------------------------------
const TEST_RUNNERS = /\b(vitest|jest|mocha|cucumber|npm (run )?test|npx (vitest|jest)|flutter test|dart test|make (check|bdd|test|audit|flavour-parity)|golpo-plugin test)\b/;

/**
 * Returns the list of violations (strings) for the repository at `root`; empty when every workflow
 * and action stays on the allowlist.
 */
export function checkRepository(root) {
  const v = [];
  const add = (where, msg) => v.push(`${where}: ${msg}`);
  const wfDir = join(root, '.github', 'workflows');
  const actDir = join(root, '.github', 'actions');
  const scanned = { sdkTests: false, mockStore: false, templates: false, docs: false, mockPlugin: false };
  const localActions = {};

  const readYaml = (file) => {
    try {
      return parseYaml(readFileSync(file, 'utf8'));
    } catch (e) {
      add(relative(root, file), `cannot be read safely (${e.message}); the guard refuses what it cannot read`);
      return null;
    }
  };

  // Local actions first (workflows refer to them).
  for (const f of listFiles(actDir)) {
    if (!/\/action\.ya?ml$/.test(f)) {
      add(relative(root, f), 'only action.yml files belong under .github/actions');
      continue;
    }
    const doc = readYaml(f);
    if (!doc) continue;
    const name = relative(actDir, dirname(f));
    localActions[name] = { doc, file: relative(root, f) };
  }

  const workflowFiles = listFiles(wfDir);
  if (!workflowFiles.length && !Object.keys(localActions).length && existsSync(join(root, '.github'))) {
    // nothing to check
  }
  for (const f of workflowFiles) {
    if (!/\.ya?ml$/.test(f)) {
      add(relative(root, f), 'a file in .github/workflows that is not a workflow');
      continue;
    }
    const doc = readYaml(f);
    if (!doc) continue;
    const file = relative(root, f);
    const text = readFileSync(f, 'utf8');
    const rest = withoutPrereleaseJob(file, text);
    if (rest === null) {
      if (doc.jobs?.prerelease !== undefined) add(`${file} job prerelease`, `is not word for word the approved job in ${PRERELEASE_FILE}, as the end of ${PRERELEASE_WORKFLOW}`);
      checkWorkflow(file, doc, text);
    } else {
      checkAroundPrerelease(file, doc);
      checkWorkflow(file, parseYaml(rest), rest);
    }
  }
  for (const [name, a] of Object.entries(localActions)) checkAction(name, a);

  /** What the approved job relies on outside its own text: it waits for every other job, and nothing is set for it. */
  function checkAroundPrerelease(file, doc) {
    for (const id of Object.keys(doc.jobs)) if (id !== 'prerelease' && !doc.jobs.prerelease.needs.includes(id)) add(`${file} job prerelease`, `does not wait for the job ${id}: add it to \`needs\` here and in ${PRERELEASE_FILE}`);
    for (const k of Object.keys(doc.env ?? {})) if (!WORKFLOW_ENV.includes(k)) add(file, `the variable ${k} may not be set for all jobs, because the job that may write would get it; set it in the job that needs it`);
  }

  // ---- structure of a workflow --------------------------------------------------------------
  function checkWorkflow(file, doc, text) {
    const known = ['name', 'on', 'permissions', 'concurrency', 'defaults', 'env', 'jobs'];
    for (const k of Object.keys(doc)) if (!known.includes(k)) add(file, `unknown top-level key "${k}"`);
    const on = doc.on;
    if (!on || typeof on !== 'object' || Array.isArray(on)) add(file, 'the triggers must be a mapping with push (branch main only) and workflow_dispatch');
    else {
      for (const [ev, cfg] of Object.entries(on)) {
        if (ev === 'workflow_dispatch') {
          if (cfg !== '') add(file, 'workflow_dispatch takes no inputs');
        } else if (ev === 'push') {
          const keys = cfg && typeof cfg === 'object' ? Object.keys(cfg) : [];
          const branches = cfg?.branches;
          if (keys.length !== 1 || keys[0] !== 'branches' || !Array.isArray(branches) || branches.length !== 1 || branches[0] !== 'main') {
            add(file, 'push may only list the branch main (on.push.branches: [main])');
          }
        } else add(file, `the trigger "${ev}" is not allowed (only push on main and workflow_dispatch)`);
      }
    }
    const dr = doc.defaults;
    if (dr !== undefined && (Object.keys(dr).join() !== 'run' || Object.keys(dr.run ?? {}).join() !== 'shell' || !['bash', 'sh'].includes(dr.run.shell))) add(file, 'defaults may only set run.shell to bash or sh (no working-directory)');
    const perm = doc.permissions;
    if (!perm || typeof perm !== 'object' || Object.keys(perm).length !== 1 || perm.contents !== 'read') {
      add(file, 'permissions must be exactly `contents: read` (the token only reads the repository)');
    }
    const code = stripShellComments(text);
    if (/\bsecrets\./.test(code) || /\b\w*(TOKEN|SECRET|PASSWORD|API_KEY|CREDENTIAL)\w*\b/.test(code)) {
      add(file, 'no secrets, tokens or credentials may appear in a workflow');
    }
    if (/podman/i.test(code)) add(file, 'no podman in a hosted workflow (it runs in the job container itself)');
    const jobs = doc.jobs;
    if (!jobs || typeof jobs !== 'object') {
      add(file, 'no jobs');
      return;
    }
    for (const [jobId, job] of Object.entries(jobs)) {
      const where = `${file} job ${jobId}`;
      if (typeof job !== 'object') {
        add(where, 'cannot be read');
        continue;
      }
      if (job.uses !== undefined) {
        add(where, `a reusable workflow ("uses: ${job.uses}") is refused: the guard cannot read its steps. ${OWNER_RULE}`);
        continue;
      }
      for (const k of Object.keys(job)) {
        if (!['runs-on', 'container', 'timeout-minutes', 'env', 'steps', 'name', 'outputs'].includes(k)) add(where, `the job key "${k}" is not allowed (no services, matrix, needs, permissions or reusable workflows)`);
      }
      for (const [k, val] of Object.entries(job.outputs ?? {})) if (!/^\$\{\{ steps\.[\w-]+\.outputs\.[\w-]+ \}\}$/.test(val)) add(where, `the output "${k}" may only be the output of a step`);
      const image = job.container?.image;
      if (job.container !== undefined && !/@sha256:[0-9a-f]{64}$/.test(String(image))) add(where, 'the job container image must be pinned by digest (@sha256:...)');
      if (typeof job['runs-on'] !== 'string' || !/^ubuntu-[\w.-]+$/.test(job['runs-on'])) add(where, 'runs-on must be a hosted ubuntu runner (no self-hosted, no macOS, no windows)');
      const baseEnv = { ...(doc.env ?? {}), ...(job.env ?? {}) };
      (Array.isArray(job.steps) ? job.steps : []).forEach((step, n) => checkStep(`${where} step ${n + 1}${step?.name ? ` (${step.name})` : ''}`, step, baseEnv, 'workflow'));
      if (!Array.isArray(job.steps)) add(where, 'no steps');
    }
  }

  function checkAction(name, { doc, file }) {
    const where = `${file}`;
    if (doc.runs?.using !== 'composite') {
      add(where, 'a local action must be a composite action (steps the guard can read)');
      return;
    }
    const steps = Array.isArray(doc.runs.steps) ? doc.runs.steps : [];
    const code = stripShellComments(readFileSync(join(root, file), 'utf8'));
    if (/podman/i.test(code)) add(where, 'no podman in a hosted action');
    if (/\bsecrets\./.test(code)) add(where, 'no secrets in a hosted action');
    steps.forEach((step, n) => checkStep(`${where} step ${n + 1}${step?.name ? ` (${step.name})` : ''}`, step, { PACKAGES: '(input)' }, 'action'));
  }

  function checkStep(where, step, baseEnv) {
    if (!step || typeof step !== 'object') {
      add(where, 'cannot be read');
      return;
    }
    for (const k of Object.keys(step)) if (!STEP_KEYS.includes(k)) add(where, `the step key "${k}" is not allowed`);
    if (step.shell !== undefined && !['bash', 'sh'].includes(step.shell)) add(where, `the shell "${step.shell}" is not allowed`);
    for (const k of Object.keys(step.with ?? {})) if (!WITH_KEYS.includes(k)) add(where, `the input "${k}" is not allowed`);
    if (step.uses !== undefined) {
      if (step.run !== undefined) add(where, 'a step has either uses or run');
      const u = String(step.uses);
      if (u.startsWith('./')) {
        const key = u.replace(/^\.\/\.github\/actions\//, '');
        if (!u.startsWith('./.github/actions/') || !localActions[key]) add(where, `the local action ${u} is not under .github/actions`);
        const pk = step.with?.packages;
        if (pk !== undefined) for (const p of String(pk).split(/\s+/).filter(Boolean)) if (!APT_PACKAGES.has(p)) add(where, `the package "${p}" is not on the list (${[...APT_PACKAGES].join(', ')})`);
        return;
      }
      const m = /^([\w.-]+\/[\w./-]+?)@([0-9a-f]{40})$/.exec(u);
      if (!m) {
        add(where, `"uses: ${u}" is not pinned to a full commit sha (and third-party actions are refused: ${OWNER_RULE})`);
        return;
      }
      if (!(m[1] in PINNED_ACTIONS)) add(where, `the action ${m[1]} is not on the list (${Object.keys(PINNED_ACTIONS).join(', ')}). ${OWNER_RULE}`);
      return;
    }
    if (typeof step.run !== 'string') {
      add(where, 'neither uses nor run');
      return;
    }
    if (step.run.includes('${{')) add(where, 'a workflow expression (${{ }}) inside a run script cannot be checked; pass it through env instead');
    const env = { ...baseEnv, ...(step.env ?? {}) };
    let cmds;
    try {
      cmds = shellCommands(step.run);
    } catch (e) {
      add(where, `the script cannot be read safely (${e.message})`);
      return;
    }
    checkCommands(where, cmds, env, { greps: [], seds: [], assigns: {} });
  }

  function refuse(where, cmd, why) {
    add(where, `"${cmd.join(' ')}" is refused${why ? ` (${why})` : ''}. ${OWNER_RULE} A command must be on the allowlist in tools/ci/no-torrent-tests.mjs; see docs/ci.md.`);
  }

  function checkCommands(where, cmds, env, runLevel, startCwd = '.', startUser = 'root') {
    let cwd = startCwd;
    let subCwd = startCwd;
    let prevSub = false;
    for (const c of cmds) {
      // Commands read from a $( ) substitution keep their own folder; a cd there does not leak out.
      if (c.sub && !prevSub) subCwd = cwd;
      prevSub = c.sub;
      const cur = () => (c.sub ? subCwd : cwd);
      const setCwd = (d) => {
        if (c.sub) subCwd = d;
        else cwd = d;
      };
      let argv = c.argv;
      for (const [k, val] of Object.entries(c.assigns)) runLevel.assigns[k] = val;
      if (!argv.length) continue;
      let user = startUser;
      const inlineEnv = { ...c.assigns };
      for (let guard = 0; guard < 8; guard++) {
        if (argv[0] === 'runuser') {
          if (argv[1] !== '-u' || argv[2] !== 'golpo' || argv[3] !== '--') {
            refuse(where, argv, 'runuser must be `runuser -u golpo --`');
            argv = [];
            break;
          }
          user = 'golpo';
          argv = argv.slice(4);
        } else if (argv[0] === 'env') {
          let k = 1;
          while (k < argv.length && /^[A-Za-z_][A-Za-z0-9_]*=/.test(argv[k])) {
            inlineEnv[argv[k].slice(0, argv[k].indexOf('='))] = argv[k].slice(argv[k].indexOf('=') + 1);
            k++;
          }
          argv = argv.slice(k);
        } else break;
      }
      if (!argv.length) continue;
      const here = { where, env: { ...env, ...inlineEnv }, user, cwd: cur(), runLevel };
      for (const av of expandLoops(argv, c.loops)) {
        if (av[0] === 'cd') {
          if (av.length !== 2 || /[$`]/.test(av[1])) refuse(where, av, 'cd needs one fixed folder');
          else setCwd(join(cur(), av[1]).replace(/^\.\//, '') || '.');
          continue;
        }
        if ((av[0] === 'sh' || av[0] === 'bash') && av[1] === '-c' && av[2] !== undefined) {
          let inner;
          try {
            inner = shellCommands(av[2]);
          } catch (e) {
            add(where, `the nested script cannot be read safely (${e.message})`);
            continue;
          }
          // The inner script runs as the same user, in the same folder, and shares the run script's grep list.
          checkCommands(where, inner, here.env, runLevel, cur(), user);
          continue;
        }
        checkOne(here, av);
      }
    }
  }

  function expandLoops(argv, loops) {
    const names = Object.keys(loops ?? {}).filter((n) => argv.some((a) => a.includes(`$${n}`) || a.includes(`\${${n}}`)));
    if (!names.length) return [argv];
    const n = names[0];
    return loops[n].map((val) => argv.map((a) => a.split(`\${${n}}`).join(val).split(`$${n}`).join(val)));
  }

  function checkOne(ctx, argv) {
    const { where, env, user, cwd } = ctx;
    const [cmd, ...args] = argv;
    if (/[$`]/.test(cmd)) return refuse(where, argv, 'the command name is not fixed text');
    const needGolpo = (reason) => {
      if (user !== 'golpo') add(where, `"${argv.join(' ')}" must run as the non-root user (runuser -u golpo --)${reason ? `: ${reason}` : ''}`);
    };
    switch (cmd) {
      case 'grep':
        ctx.runLevel.greps.push({ cwd, args });
        return;
      case 'sed':
        ctx.runLevel.seds.push({ args });
        return;
      case 'echo':
      case 'tr':
      case 'sort':
      case 'tee':
      case 'mkdir':
      case 'chown':
      case ':':
      case 'true':
        return;
      case 'apt-get': {
        const rest = args.filter((a) => !a.startsWith('-'));
        if (rest[0] === 'update' && rest.length === 1) return;
        if (rest[0] !== 'install') return refuse(where, argv, 'only apt-get update and apt-get install');
        for (const p of rest.slice(1)) if (!APT_PACKAGES.has(p) && !['$PACKAGES', '${PACKAGES}'].includes(p)) refuse(where, argv, `the package "${p}" is not on the list`);
        return;
      }
      case 'curl': {
        const url = args.filter((a) => /^https?:\/\//.test(a));
        if (url.length !== 1 || !/^https:\/\/(mock-store\.golpo\.test|localhost|127\.0\.0\.1)(:\d+)?\//.test(url[0])) refuse(where, argv, 'curl may only reach the mock store on this machine');
        return;
      }
      case 'sh':
      case 'bash': {
        const script = args.find((a) => !a.startsWith('-'));
        if (script === 'tools/ci/install-toolchain.sh') return scanScript(where, script);
        if (script === 'tools/ci/install-android.sh') return scanScript(where, script);
        if (script === 'tools/ci/prepare.sh') {
          needGolpo();
          scanScript(where, script);
          for (const lock of listFiles(root).filter((f) => f.endsWith('package-lock.json'))) v.push(...lifecycleViolations(root, relative(root, dirname(lock)) || '.').map((m) => `${where}: ${m}`));
          return;
        }
        if (script === 'tools/ci/warm-npm-cache.sh') {
          needGolpo();
          return scanScript(where, script);
        }
        return refuse(where, argv);
      }
      case 'make': {
        needGolpo();
        if (args.length !== 1) return refuse(where, argv, 'make takes exactly one target here');
        const target = args[0];
        if (target === 'check') {
          const steps = env.GOLPO_CHECK_STEPS;
          if (!steps) return refuse(where, argv, 'make check without GOLPO_CHECK_STEPS runs the test and bdd steps');
          const list = steps.split(',');
          if (!list.length || list.some((s) => !CHECK_STEPS_OK.has(s))) return refuse(where, argv, `GOLPO_CHECK_STEPS=${steps} must be a subset of format, analyze, trace`);
          if (recipeOf('check') !== 'tools/check.sh') add(where, 'the Makefile target `check` is no longer exactly `tools/check.sh`; the guard cannot tell what it runs');
          return;
        }
        const recipes = {
          'mock-store-node': 'sh tools/mock-store/node.sh start',
          'mock-store-node-stop': 'sh tools/mock-store/node.sh stop',
          'mock-store-conformance': 'sh tools/mock-store/conformance.sh',
          'build-android-open-test': 'tools/android/build-test.sh open',
        };
        if (!(target in recipes)) return refuse(where, argv, `make ${target} is not on the list`);
        if (recipeOf(target) !== recipes[target]) add(where, `the Makefile recipe of ${target} changed: the guard cannot tell what it runs`);
        if (prerequisitesOf(target) !== '') add(where, `the Makefile target ${target} has prerequisites: the guard cannot tell what they run`);
        if (target === 'mock-store-conformance') scanMockStore(where, true);
        if (target === 'build-android-open-test') scanApkBuild(where);
        return;
      }
      case 'npm': {
        needGolpo();
        let a = args.slice();
        let dir = cwd;
        if (a[0] === '--prefix') {
          dir = a[1];
          a = a.slice(2);
        }
        const sub = a[0];
        if (sub === 'ci') {
          for (const m of lifecycleViolations(root, dir)) add(where, m);
          return;
        }
        if (sub === 'run' && dir === SDK_DIR) {
          const name = a[1];
          if (!(name in SDK_SCRIPTS)) return refuse(where, argv, `the SDK script "${name}" is not on the list (${Object.keys(SDK_SCRIPTS).join(', ')})`);
          return expandNpmScript(where, SDK_DIR, name, new Set());
        }
        if (sub === 'test' && dir === MOCK_STORE_DIR) return scanMockStore(where, false);
        return refuse(where, argv, 'npm test or npm run of this package is not on the list');
      }
      case 'npx': {
        needGolpo();
        if (args[0] === 'tsc' && cwd === SDK_DIR) return;
        if (args[0] === 'vitest' && args[1] === 'run' && cwd === SDK_DIR) return checkSdkVitest(ctx, argv, args.slice(2));
        return refuse(where, argv);
      }
      case 'node': {
        needGolpo();
        if (cwd === SDK_DIR && args[0] === 'bin/golpo-plugin.js' && args[1] === 'docs' && args.slice(2).every((x) => x === '--sources')) return;
        if (cwd === '.' && args.join(' ') === 'tools/ci/whats-new.mjs output build/whats-new/output.txt') return scanModules(where, args[0]);
        return refuse(where, argv, 'only `node bin/golpo-plugin.js docs [--sources]` in the SDK, and `node tools/ci/whats-new.mjs output build/whats-new/output.txt`');
      }
      default:
        return refuse(where, argv);
    }
  }

  /** The recipe lines of a Makefile target, joined by newlines (null when the target is missing). */
  function recipeOf(target) {
    const m = new RegExp(`^${target}:[^\\n]*\\n((?:\\t[^\\n]*(?:\\n|$))*)`, 'm').exec(readText('Makefile'));
    return m ? m[1].split('\n').map((l) => l.replace(/^\t/, '')).filter(Boolean).join('\n') : null;
  }

  /** What stands behind `target:` on every such line of the Makefile, without the help text (make runs all of it first). */
  function prerequisitesOf(target) {
    return [...readText('Makefile').matchAll(new RegExp(`^${target}[ \\t]*:([^\\n]*)`, 'gm'))].map((m) => m[1].replace(/#.*$/, '').trim()).filter(Boolean).join(' ');
  }

  function readText(rel) {
    try {
      return readFileSync(join(root, rel), 'utf8');
    } catch {
      return '';
    }
  }

  function scanScript(where, rel) {
    const body = stripShellComments(readText(rel));
    if (!body) add(where, `${rel} is missing or empty`);
    const hit = TEST_RUNNERS.exec(body);
    if (hit) add(where, `${rel} runs a test command ("${hit[0]}")`);
    if (FORBIDDEN_WORDS.test(body)) add(where, `${rel} mentions torrents or debrid providers`);
  }

  /** A Node script and everything it imports. Quotes and commas go first, so that ['make', ['bdd']] reads like `make bdd`. */
  function scanModules(where, start) {
    const files = [start];
    for (const rel of files) { // the list grows while it is read
      const code = readText(rel).replace(/^\s*\/\/.*$/gm, '')
        .replaceAll('cucumber\\.cjs', ''); // a file name in a pattern of classify.mjs; with the backslash it is no command
      if (!code.trim()) add(where, `${rel} is missing or empty`);
      const hit = TEST_RUNNERS.exec(code.replace(/[\s'"`,[\]]+/g, ' '));
      if (hit) add(where, `${rel} runs a test command ("${hit[0]}")`);
      if (FORBIDDEN_WORDS.test(code)) add(where, `${rel} mentions torrents or debrid providers`);
      if (/\brequire\s*\(|\bcreateRequire\b|\bimport\s*\(\s*(?!['"][^'"]+['"]\s*\))/.test(code)) add(where, `${rel} loads a file that the guard cannot name`);
      for (const [, , name] of code.matchAll(/(?:\bfrom|\bimport)\s*(?:\(\s*)?(['"])([^'"\n]+)\1/g)) {
        if (name.startsWith('node:')) continue;
        const next = join(dirname(rel), name);
        if (!/^\.\.?\//.test(name)) add(where, `${rel} imports ${name}, a package that the guard does not read`);
        else if (!files.includes(next)) files.push(next);
      }
    }
  }

  /** The APK build compiles and checks a file. Its scripts may run no test, no app and no script that is not scanned too. */
  function scanApkBuild(where) {
    for (const rel of APK_SCRIPTS) {
      scanScript(where, rel);
      const body = stripShellComments(readText(rel));
      if (rel !== 'tools/lib/toolchain.sh') {
        for (const m of body.matchAll(/\b(?:flutter_cmd|dart_cmd|fvm|flutter|dart)[ \t]+(?![ \t]*build apk\b)[a-z][^\n]*/g)) add(where, `${rel} starts "${m[0].trim()}"; the APK build may start only \`flutter_cmd build apk\``);
      }
      if (/\bgradlew?\b[^\n]*\b(?:test|check|connected)\w*/i.test(body)) add(where, `${rel} starts a Gradle test task`);
      for (const m of body.matchAll(/[\w./-]+\.(?:sh|mjs|cjs|js)\b/g)) {
        const name = m[0].split('/').pop();
        if (name !== 'test-apk.mjs' && !APK_SCRIPTS.some((s) => s.endsWith(`/${name}`))) add(where, `${rel} names ${m[0]}, a script that the guard does not read`);
      }
    }
  }

  function scanMockStore(where, withPlugin) {
    const dirs = [join(root, MOCK_STORE_DIR, 'test')];
    if (withPlugin) dirs.push(join(root, 'plugins', 'org.golpo.mockstore'));
    for (const d of dirs) {
      const files = listFiles(d, ['node_modules', '.git', 'build', 'dist']);
      if (!files.length) add(where, `${relative(root, d)} has no files: the guard cannot check what the test runs`);
      for (const f of files) if (mentions(f)) add(where, `${relative(root, f)} (run by this command) mentions torrents or debrid providers`);
    }
    const conf = readText('tools/mock-store/conformance.sh');
    if (withPlugin && /librivox|torrent|debrid/i.test(stripShellComments(conf))) add(where, 'tools/mock-store/conformance.sh runs something about LibriVox, torrents or debrid');
  }

  function expandNpmScript(where, dir, name, seen) {
    if (seen.has(name) || seen.size > 60) return;
    seen.add(name);
    let scripts = {};
    try {
      scripts = JSON.parse(readText(`${dir}/package.json`)).scripts ?? {};
    } catch {
      /* reported below */
    }
    if (typeof scripts[name] !== 'string') return add(where, `the script ${name} does not exist in ${dir}/package.json`);
    let cmds;
    try {
      cmds = shellCommands(scripts[name]);
    } catch (e) {
      return add(where, `the script ${name} cannot be read safely (${e.message})`);
    }
    for (const c of cmds) {
      const [cmd, ...a] = c.argv;
      if (cmd === 'npm' && a[0] === 'run') {
        expandNpmScript(where, dir, a[1], seen);
      } else if (cmd === 'tsc' || cmd === 'eslint') {
        /* compiler and linter: no test runs */
      } else if (cmd === 'node' && /^scripts\/[\w.-]+\.mjs$/.test(a[0] ?? '')) {
        const file = join(root, dir, a[0]);
        if (!existsSync(file)) add(where, `${dir}/${a[0]} (run by npm run ${name}) is missing`);
        else if (mentions(file)) add(where, `${dir}/${a[0]} (run by npm run ${name}) mentions torrents or debrid providers`);
        if (a[0] === 'scripts/walkthrough.mjs') scanTemplates(where, dir);
        if (a[0] === 'scripts/docs-test.mjs') scanDocsSamples(where);
      } else {
        add(where, `npm run ${name} runs "${c.argv.join(' ')}", which is not tsc, eslint or a node script of the package. ${OWNER_RULE}`);
      }
    }
  }

  function scanTemplates(where, dir) {
    if (scanned.templates) return;
    scanned.templates = true;
    for (const f of listFiles(join(root, dir, 'templates'))) if (mentions(f)) add(where, `${relative(root, f)} (a template the walkthrough runs) mentions torrents or debrid providers`);
  }

  function scanDocsSamples(where) {
    if (scanned.docs) return;
    scanned.docs = true;
    for (const f of listFiles(join(root, 'docs', 'plugins')).filter((x) => x.endsWith('.md'))) {
      const text = readFileSync(f, 'utf8');
      for (const m of text.matchAll(/^(```|~~~)[^\n]*\n([\s\S]*?)^\1/gm)) {
        if (FORBIDDEN_WORDS.test(m[2])) add(where, `a code sample in ${relative(root, f)} (run by the docs sample check) mentions torrents or debrid providers`);
      }
    }
  }

  function checkSdkVitest(ctx, argv, rest) {
    const { where } = ctx;
    const hasVar = rest.some((a) => a === '$args' || a === '${args}');
    const other = rest.filter((a) => a !== '$args' && a !== '${args}');
    if (other.length) return refuse(where, argv, 'only the exclusion list from the grep step may follow `vitest run`');
    // The grep that builds the exclusion list: `grep -rliE '<pattern>' test` in the SDK folder, turned into
    // --exclude arguments by sed, earlier in the same run script.
    const grep = ctx.runLevel.greps.find((g) => g.cwd === SDK_DIR && /^-[a-zA-Z]+$/.test(g.args[0] ?? '') && ['r', 'l', 'i', 'E'].every((f) => g.args[0].includes(f)) && g.args[2] === 'test');
    const excludes = ctx.runLevel.seds.some((x) => x.args.join(' ').includes('--exclude')) && 'args' in ctx.runLevel.assigns && 'skip' in ctx.runLevel.assigns;
    if (!hasVar || !grep || !excludes) return refuse(where, argv, 'the SDK tests run without an exclusion of the files that mention torrents or debrid providers (needs `skip=$(cd packages/plugin_sdk && grep -rliE <pattern> test)` turned into --exclude arguments in `args`)');
    const pattern = grep.args[1];
    let re;
    try {
      re = new RegExp(pattern, 'i');
    } catch {
      return add(where, `the exclusion pattern "${pattern}" cannot be read`);
    }
    const cfg = readText(`${SDK_DIR}/vitest.config.ts`);
    if (!/include:\s*\[\s*['"]test\/\*\*\/\*\.test\.ts['"]\s*\]/.test(cfg)) add(where, `${SDK_DIR}/vitest.config.ts no longer includes only test/**/*.test.ts: the guard cannot tell which files run`);
    const testDir = join(root, SDK_DIR, 'test');
    const files = listFiles(testDir);
    if (!files.length) add(where, `${SDK_DIR}/test has no files`);
    for (const f of files) {
      const text = readFileSync(f, 'utf8');
      if (re.test(text)) continue; // left out by the workflow's own grep
      if (FORBIDDEN_WORDS.test(text)) add(where, `${relative(root, f)} mentions torrents or debrid providers but the exclusion pattern "${pattern}" does not leave it out`);
    }
  }

  return v;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const root = process.argv[2] ?? join(here, '..', '..');
  const found = checkRepository(root);
  if (found.length) {
    console.error(`ci workflow guard: ${found.length} problem(s)\n${OWNER_RULE}\n`);
    for (const m of found) console.error(`- ${m}`);
    process.exit(1);
  }
  console.log('ci workflow guard: PASS (every workflow command is on the allowlist)');
}
