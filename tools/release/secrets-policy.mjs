// The secrets policy (add-open-distribution task 4.8, design D5 and D6): only `release-publish` and `release-withdraw`, and
// the signing commands they are made of, read a secret of the owner, only from a path or a variable the owner gives at that
// moment. Nothing under .github/, no other script and no document names or holds one. The secrets themselves are described
// in docs/releasing.md, "The secrets of a release".
//
//   node tools/release/secrets-policy.mjs [repository root]     exit 0 clean, 1 with one line for each finding
//
// Its test (`npm test -- secrets-policy`) runs in `make check`. A finding names the file, the line and the rule, never the
// text of the line, which could hold the secret.
//
// THE RULES. "Never" binds everybody, the two release commands too; the others bind every file without an entry in ENTRIES.
//   variable    reads an environment variable whose name says that it holds a secret or the place of one
//   opens       opens, makes or uses a private key, or asks for a password (Node's crypto, keytool, apksigner, openssl, ...)
//   starts      imports or starts one of the owner's signing commands
//   login       uses the login that the `gh` command keeps
//   store       never: takes a secret out of a keychain, a password manager or the file of another program
//   fixed       never: names the place of a key, so that it could be read without the owner naming it
//   inline      never: a password in a command line, or a value to fall back on when a secret variable is not set
//   workflow    never: a file under .github/ that uses a secret or a token, or that cannot be read safely. One job is left out, only
//               word for word: `prerelease`, with the token that GitHub makes for the run (tools/ci/prerelease-job.yml)
//   held        never: a private key or a keystore in a file
//   document    never: a document that tells a workflow or a script where a secret of the release is
//
// KNOWN LIMITS. This finds slips and careless changes. It does not stop somebody who wants to hide something:
// - It reads text, it does not run or follow code. A variable name put together at run time (outside `env[...]`), a name read
//   from a file, a whole environment that is copied or printed, and code in a downloaded package are not seen.
// - "Says that it holds a secret" goes by the words in SECRET_WORDS. A secret in a variable called FOO is not seen.
// - A plain file read (`readFileSync(process.argv[2])`) looks like any other. It is found by what is done with the key.
// - A child process inherits the environment. If the owner exports a secret and then runs another command, that command and
//   everything it starts can read it. Nothing here can prevent that; the guide says not to export one.
// - Tests make throwaway keys all the time, so in a test only `store`, `fixed`, `inline`, `held` and a direct read of a
//   secret variable count.
// - Scripts are looked at, not the code of the app and the packages (Dart, Kotlin, Swift): it never runs on the owner's Mac as a tool.
// - Only lines that are a comment from their beginning are left out. A comment after code is read as code.
// - The name of a variable that one file holds and another one uses to read the environment is not seen.
// - Text that looks like a token, and keys in the history, are the part of `make secret-scan` (gitleaks and
//   tools/hooks/keystore-scan.mjs). What a workflow may run at all is the part of tools/ci/no-torrent-tests.mjs.
import { spawnSync } from 'node:child_process';
import { existsSync, lstatSync, readFileSync, readdirSync, realpathSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseYaml, withoutPrereleaseJob } from '../ci/no-torrent-tests.mjs';
import { judge } from '../hooks/keystore-scan.mjs';

/** The commands that read a secret of the owner; release-withdraw (task 4.11) reads the releases token only. */
export const RELEASE_COMMANDS = Object.freeze(['release-publish', 'release-withdraw'].flatMap((n) => [`tools/release/${n}.mjs`, `tools/release/${n}.sh`]));

const OWNER_STEP = 'a signing step of release-publish, which the owner can also start alone';
const TEST_KEYS = 'takes a TEST ONLY key, which is public, out of the test fixtures';
const DEV_KEY = 'development only: makes a throwaway key of its own in a git-ignored folder; the app does not trust it';
const SDK = 'the tool of plugin authors, for THEIR key, which they name with --key or GOLPO_PLUGIN_KEY; no key of the owner is given to it';

/**
 * Every other file that does what a rule forbids, with the reason why it may: { file: { rules, variables, why } }. A rule or a
 * variable that the file no longer needs is a finding too, so the list cannot grow old. `gh` allows single commands of gh, word for word,
 * where the rule `login` would allow them all. No entry can lift a "never", except `fixed` and `inline` in a test.
 */
export const ENTRIES = Object.freeze({
  // the owner's keys: the file is an argument that the owner types, the password is typed at a question
  'tools/release/sign-apk.sh': { rules: ['starts'], why: `${OWNER_STEP}: turns core dumps off and hands its arguments on` },
  'tools/release/sign-apk.mjs': { rules: ['opens', 'starts'], why: `${OWNER_STEP}: the Android key, --keystore FILE` },
  'tools/release/sign-release.sh': { rules: ['starts'], why: `${OWNER_STEP}: turns core dumps off and hands its arguments on` },
  'tools/release/sign-release.mjs': { rules: ['opens', 'starts'], why: `${OWNER_STEP}: the release signing key, --key FILE; also makes it, once` },
  'tools/release/signing-command.mjs': { rules: ['opens'], why: 'the question for the password that the signing commands share; it knows no key and no place' },
  'tools/release/owner-run.mjs': { rules: ['starts'], gh: ['config get -h github.com user'], why: 'what the two release commands share: it asks for the releases token on the terminal, and asks gh for the NAME of its account, never for its token' },
  'tools/release/release-key.mjs': { rules: ['opens', 'starts'], why: 'the part of `new-key` that makes a key file, where the owner says; no other command imports it' },
  // the plugin key is used before a release and not in the publish run, because the signed plugins are part of the tagged source
  'tools/release/sign-first-party.sh': { rules: ['starts'], why: 'the owner signs the plugins before the tag: turns core dumps off and hands its arguments on' },
  'tools/release/sign-first-party.mjs': { rules: ['starts'], variables: ['GOLPO_SIGN_KEY'], why: 'the owner signs the plugins before the tag: --key FILE, or KEY=FILE of make in GOLPO_SIGN_KEY, which holds a path and never a key' },
  Makefile: { rules: ['starts'], variables: ['KEY', 'GOLPO_SIGN_KEY', 'KEYSTORE', 'SIGNING_KEY', 'GOLPO_PUBLISH_KEYSTORE', 'GOLPO_PUBLISH_SIGNING_KEY'], why: '`make sign-first-party KEY=FILE` and `make release-publish KEYSTORE=FILE SIGNING_KEY=FILE` hand the paths that the owner types to sign-first-party.sh and release-publish.sh' },
  'tools/release/rehearse-key.mjs': { rules: ['starts'], variables: ['KEYS'], why: 'practises the runbook with two throwaway keys in a temporary home (KEYS is a folder there); it refuses a command that names another place' },
  'tools/release/test/release-key-runbook.test.mjs': { rules: ['fixed', 'inline'], why: 'its places are in a temporary home, and its passwords are examples that the rehearsal must refuse' },
  // no key of the owner
  'packages/plugin_sdk/src/sign/commands.ts': { rules: ['opens'], why: SDK },
  'packages/plugin_sdk/src/sign/keys.ts': { rules: ['opens'], variables: ['GOLPO_PLUGIN_KEY'], why: SDK },
  'plugins/org.golpo.librivox/scripts/sign-dev.sh': { rules: ['opens'], why: DEV_KEY },
  'plugins/org.golpo.mockstore/scripts/sign-dev.sh': { rules: ['opens'], variables: ['GOLPO_PLUGIN_KEY'], why: `${DEV_KEY}, or takes one from GOLPO_PLUGIN_KEY` },
  'plugins/org.golpo.openlibrary/scripts/sign-dev.sh': { rules: ['opens'], why: DEV_KEY },
  'tools/bundle-plugins.sh': { variables: ['GOLPO_PLUGIN_KEY'], why: `${TEST_KEYS} and hands it to the SDK` },
  'tools/mock-store/scripts/build-plugin.sh': { variables: ['GOLPO_PLUGIN_KEY'], why: `${TEST_KEYS} and hands it to the SDK` },
  'tools/mock-store/pki/gen.sh': { rules: ['opens'], why: 'makes the throwaway certificate authority of the mock store on this machine, limited to its own names' },
  'tools/plugin-fixtures/bin/sign_revocation_list.dart': { rules: ['opens'], why: `${TEST_KEYS}, or a seed file that is not encrypted, so it does not fit the owner's key: that one signs with sign-first-party.sh revocations` },
  // the login of gh, which is no secret of a release
  'tools/ci/prerelease-job.yml': { rules: ['login'], why: 'the approved text of the CI job that adds the test APK to the releases page, with the token of its run; nothing runs this file' },
  'tools/ci/test/fake-gh-releases.mjs': { variables: ['GH_TOKEN'], why: 'the fake gh of the test of that job, which refuses to answer without the made-up value of the test' },
  'tools/ci/repo-settings.sh': { rules: ['login'], why: "the owner changes the settings of the repository with the owner's own login, after typing its name; no release command uses it" },
});

const NEVER = new Set(['store', 'fixed', 'inline', 'workflow', 'held', 'document']);
const IN_TESTS = new Set(['store', 'fixed', 'inline', 'variable']);
/** A test may hold a forbidden place or command as an example, with an entry. */
const liftable = (rule, file) => !NEVER.has(rule) || (isTest(file) && (rule === 'fixed' || rule === 'inline'));

/** The guides of the owner: the only documents that name the key files. */
export const KEY_GUIDES = Object.freeze(['docs/releasing.md', 'docs/first-party-key.md']);
/** They hold the forbidden texts, as patterns and as examples. */
const OWN_FILES = ['tools/release/secrets-policy.mjs', 'tools/release/test/secrets-policy.test.mjs'];

// ------------------------------------------------------------------------------------------------- what a secret looks like

const SECRET_WORDS = new Set(['KEY', 'KEYS', 'APIKEY', 'KEYSTORE', 'KEYCHAIN', 'TOKEN', 'TOKENS', 'SECRET', 'SECRETS', 'PASS', 'PASSWORD', 'PASSWD', 'PASSPHRASE', 'CREDENTIAL', 'CREDENTIALS', 'PAT', 'P12', 'PEM', 'AUTH']);
/** Names with such a word that hold none, with the reason. */
const NO_SECRET = [
  [/^GOLPO_BUNDLE_KEY_IS_PRODUCTION$/, 'a yes or no'],
  [/^GOLPO_SECRET_SCAN_ROOT$/, 'the folder that the secret scan looks at'],
  [/^GOLPO_DEV_CA_PEM$/, 'the certificate of the development store, which is public; the build refuses a file with a private key'],
  [/^MOCK_STORE_/, 'the invented store of the tests on this machine: every value is made up'],
  [/^PASS$/, 'the word that a passed check prints'],
];
/** Is this the name of a variable for a secret, or for the place of one? `githubToken` and `github_token` count too. */
export function isSecretName(name) {
  if (NO_SECRET.some(([re]) => re.test(name))) return false;
  return name.replace(/([a-z0-9])([A-Z])/g, '$1_$2').toUpperCase().split(/[^A-Z0-9]+/).some((word) => SECRET_WORDS.has(word));
}

const HELPERS = 'sign-apk|sign-release|sign-first-party|signing-command|release-key|owner-run|release-publish|release-withdraw';
const TARGETS = 'sign-first-party|release-publish|release-withdraw';
const SIGNING = "one of the owner's signing commands";
/** The start of another program from a program. */
const CALL = String.raw`\b(?:spawn|spawnSync|exec|execSync|execFile|execFileSync|execa|run|realRun)\s*\(`;
/** At the beginning of a shell command, also behind `exec`, `bash`, `node`, `VAR=x` and the like. */
const COMMAND = String.raw`(?:^|[;&|(\x60{]|\b(?:then|do|else|exec|sudo|xargs|bash|sh|zsh|node|env|command|time)\b)[ \t]*(?:-\w+[ \t]+)*(?:\w+=\S*[ \t]+)*[@"']*`;

/** rule -> [pattern, what it is, only in this kind of file]. Read on code without its comment lines. */
const PATTERNS = Object.freeze({
  opens: [
    [/\b(?:createPrivateKey|generateKeyPair(?:Sync)?|privateDecrypt|privateEncrypt|createSign)\b/g, "Node's private key functions"],
    [/\bimportKey\s*\(\s*['"`](?:pkcs8|jwk|raw)/g, 'a key import'],
    [/\bsetRawMode\s*\(\s*true/g, 'a hidden question'],
    [/\bstty\s+-echo\b|\bread\s+(?:-\w+\s+)*-\w*s/g, 'a hidden question'],
    [/(?<![\w-])--?(?:ks|keystore|ks-pass|key-pass|storepass|keypass|seed-file)\b(?!-)/g, 'a keystore or key file option'],
    [/\b(?:jarsigner|storePassword|keyPassword|storeFile)\b/g, 'a keystore'],
    [/\bopenssl\s+(?:pkey|pkeyutl|genpkey|genrsa|rsa|ec|ecparam|pkcs8|pkcs12)\b|\bopenssl\s[^\n]*-(?:sign|newkey|key|CAkey|passin|passout)\b/g, 'openssl with a private key'],
    [/\bkeygen\s+--out\b|\bsign\s[^\n]*\s--key\b/g, 'a signing key file'],
    [/\bssh-keygen\s[^\n]*(?:-Y\s+sign|-t\s)/g, 'ssh-keygen with a private key'],
    [/\bgpg2?\s[^\n]*(?:--(?:detach-|clear)?sign|--import|--export-secret)/g, 'gpg with a private key'],
  ],
  starts: [
    // a whole string of a program: an import, or the argument of a call; a message has more words in it
    [new RegExp(`(['"\`])(?:[^'"\`\\s]*/)?(?:${HELPERS})\\.(?:mjs|sh)\\1`, 'g'), SIGNING, 'program'],
    [new RegExp(`${CALL}[^;\\n]*(?:(?:${HELPERS})\\.(?:mjs|sh)|\\bmake\\b[^;\\n]*\\b(?:${TARGETS}))\\b`, 'g'), SIGNING, 'program'],
    [new RegExp(`${COMMAND}[^\\s;&|]*(?:${HELPERS})\\.(?:mjs|sh)\\b`, 'gm'), SIGNING, 'shell'],
    [new RegExp(`${COMMAND}(?:make|\\$\\(MAKE\\))[ \\t]+(?:[^\\s;&|]+[ \\t]+)*(?:${TARGETS})\\b`, 'gm'), SIGNING, 'shell'],
  ],
  login: [
    [new RegExp(`${COMMAND}gh[ \\t]+(?:api|auth|release|repo|secret|variable|workflow|run|pr|issue)\\b`, 'gm'), 'the gh command', 'shell'],
    // with its arguments, when they are a list of plain strings and nothing else: see ghCommand
    [new RegExp(`${CALL}\\s*['"\`](?:[^'"\`\\s]*/)?gh\\b(?:['"\`]\\s*,\\s*\\[[^\\]]*\\])?`, 'g'), 'the gh command', 'program'],
  ],
  store: [
    [/\bsecurity\s+(?:-\w+\s+)*(?:find-(?:generic|internet)-password|unlock-keychain|export)\b/g, 'the keychain'],
    [/['"`]find-(?:generic|internet)-password['"`]/g, 'the keychain'],
    [/\bgh['"`,\s[]+auth['"`,\s]+token\b/g, 'the login of gh'],
    [/\bgh['"`,\s[]+auth['"`,\s]+status\b[^;)]*?(?:--show-token\b|(?<=['"`\s])-t\b)/g, 'the login of gh'],
    [/\bgh['"`,\s[]+config['"`,\s]+(?:get|list)\b[^;)]*?\boauth_token\b/g, 'the login of gh'],
    [/\bgh\/hosts\.yml\b|(?<![\w])\.netrc\b|\.git-credentials\b|\bgit\s+credential\b/g, 'the credentials of another program'],
    [/\bop\s+read\b|\bop:\/\//g, 'a password manager'],
  ],
  fixed: [
    [/(?<![\w])golpo-keys\b(?=['"`/\s]|$)(?!['"`]\s*,?\s*$)|\/Volumes\/GOLPO-KEYS\b|\.config\/golpo\b/gm, 'the folder of the keys'],
    [/(?:~\/|\$HOME\b|\$\{HOME\b|\/Users\/|\/home\/|\/Volumes\/)[^\s;'"`]*\.(?:p12|pfx|jks|keystore|key|pem|p8)\b/g, 'the path of a key'],
    [/(?:\bhomedir\(\)|\benv\.HOME\b)[^\n;]{0,200}?\.(?:p12|pfx|jks|keystore|key|pem|p8)\b/g, 'the path of a key'],
  ],
  inline: [
    [/(?<![\w-])-(?:storepass|keypass)\s+(?!['"]?\$)[^\s'"`,-]\S*/g, 'a password in a command'],
    [/(?<![\w-])(?:--ks-pass|--key-pass|-passin|-passout)['"`,\s]+pass:/g, 'a password in a command'],
  ],
});

/** The arguments of a call of gh in a program, joined by a space, or null when they are not a list of plain strings. */
function ghCommand(call) {
  const list = /\[([^\]]*)\]$/.exec(call)?.[1];
  if (list === undefined || !/^\s*(?:(['"])[\w.-]+\1\s*(?:,\s*|$))+$/.test(list)) return null;
  return [...list.matchAll(/(['"])([\w.-]+)\1/g)].map((m) => m[2]).join(' ');
}

// ------------------------------------------------------------------------------------------------------- reading variables

const NAME = '[A-Za-z_$][\\w$]*';

const USES_ENVIRONMENT = /\benv\b|\bgetenv\b|\benviron(?:ment)?\b|\bfromEnvironment\b|\bENV\b|\bproperty\(/i;

/** The names under which a program holds its environment, besides `process.env`. */
function environments(code) {
  const names = new Set(['env']); // also a parameter that is called so, and `options.env`
  for (const re of [
    new RegExp(`(?<![\\w$])(${NAME})\\s*(?::[^=\\n]{0,200})?=\\s*(?:globalThis\\.)?process\\s*(?:\\?\\.|\\.)\\s*env\\b(?!\\s*[.?[])`, 'g'), // const e = process.env, (env = process.env)
    new RegExp(`(?<![\\w$])(${NAME})\\s*(?::[^=\\n]{0,200})?=\\s*process\\s*\\[\\s*['"\`]env['"\`]\\s*\\](?!\\s*[.?[])`, 'g'),
    new RegExp(`\\benv\\s+as\\s+(${NAME})`, 'g'), // import { env as e } from 'node:process'
    new RegExp(`\\benv\\s*:\\s*(${NAME})[^}\\n]*\\}\\s*=\\s*(?:process|require\\([^)]*process['"\`]\\))`, 'g'), // const { env: e } = process
  ]) for (const m of code.matchAll(re)) names.add(m[1]);
  return [...names];
}

/** Every read of a secret variable in a program: [{ index, name, fallback }]; `name` is null when it is put together. */
function programReads(code, { literals }) {
  const reads = [];
  const direct = ['process\\s*(?:\\?\\.|\\.)\\s*env', 'process\\s*\\[\\s*[\'"`]env[\'"`]\\s*\\]', 'import\\.meta\\.env', ...environments(code).map((n) => `(?<![\\w$])${n.replaceAll('$', '\\$')}`)].join('|');
  const add = (m, name) => {
    if (name !== null && !isSecretName(name)) return;
    const after = code.slice(m.index + m[0].length);
    if (/^\s*=(?![=>])/.test(after)) return; // it is set
    if (/\bdelete\s+$/.test(code.slice(Math.max(0, m.index - 10), m.index))) return;
    reads.push({ index: m.index, name, fallback: /^\s*(?:\?\?|\|\|)\s*(['"`])(?!\1)/.test(after) });
  };
  for (const m of code.matchAll(new RegExp(`(?:${direct})\\s*(?:\\?\\.|\\.)\\s*(${NAME})`, 'g'))) add(m, m[1]);
  for (const m of code.matchAll(new RegExp(`(?:${direct})\\s*(?:\\?\\.)?\\s*\\[\\s*(['"\`])([^'"\`$]*)\\1\\s*\\]`, 'g'))) add(m, m[2]);
  // Python, Ruby, Dart, Kotlin
  for (const m of code.matchAll(/\b(?:getenv|environ(?:ment)?(?:\.get)?|ENV(?:\.fetch)?|fromEnvironment)\s*[[(]\s*(['"])([^'"]*)\1/g)) add(m, m[2]);
  // a name put together inside the brackets cannot be judged
  for (const m of code.matchAll(new RegExp(`(?:${direct})\\s*(?:\\?\\.)?\\s*\\[(?=[^\\]\\n]*(?:\\+|\\$\\{|\\.join\\(|\\.concat\\())[^\\]\\n]*\\]`, 'g'))) add(m, null);
  // const { A, B: b = '' } = process.env
  for (const m of code.matchAll(new RegExp(`\\{([^{}]*)\\}\\s*(?::[^=\\n]*)?=\\s*(?:${direct})(?![\\w$]|\\s*[.[])`, 'g'))) {
    for (const part of m[1].split(',')) {
      const name = /^\s*(?:(['"`])([^'"`]+)\1|([\w$]+))/.exec(part);
      if (name && isSecretName(name[2] ?? name[3])) reads.push({ index: m.index, name: name[2] ?? name[3], fallback: /=\s*(['"`])(?!\1)/.test(part) });
    }
  }
  // the name as a string of its own, wherever it goes: env[NAME], Reflect.get(process.env, 'X'), System.getenv("X"), a list of names
  if (literals && USES_ENVIRONMENT.test(code)) for (const m of code.matchAll(/(['"`])([A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+)\1/g)) if (isSecretName(m[2])) reads.push({ index: m.index, name: m[2], fallback: false });
  return reads;
}

/** Every read in a shell script or a Makefile. A name that the script sets itself, from something else, is its own and no secret of the owner. */
function shellReads(code, { make = false } = {}) {
  const reads = [];
  const first = new Map(); // where the script first sets a name to something that is not the name itself
  for (const m of code.matchAll(/(?:^|[;&|({\s])(?:(?:export|local|readonly|declare)\s+(?:-\w+\s+)*)?([A-Za-z_]\w*)=([^\n]*)/gm)) {
    if (!new RegExp(`\\$\\{?!?${m[1]}\\b`).test(m[2]) && !first.has(m[1])) first.set(m[1], m.index);
  }
  for (const m of code.matchAll(/\bfor\s+([A-Za-z_]\w*)\s+in\b/g)) if (!first.has(m[1])) first.set(m[1], m.index);
  const add = (index, name, rest = '') => {
    if (isSecretName(name) && !(first.has(name) && first.get(name) < index)) reads.push({ index, name, fallback: /^:?[-=][^}$"']/.test(rest) });
  };
  for (const m of code.matchAll(/\$\{[!#]?([A-Za-z_]\w*)([^}\n]*)/g)) add(m.index, m[1], m[2]);
  for (const m of code.matchAll(/\$([A-Za-z_]\w*)/g)) add(m.index, m[1]);
  for (const m of code.matchAll(/\bprintenv\s+([A-Za-z_]\w*)/g)) add(m.index, m[1]);
  // `export X` hands it to every program that is started afterwards, also when the script made it itself
  for (const m of code.matchAll(/(?:^|[;&|:])[ \t]*export[ \t]+([A-Za-z_]\w*)/gm)) if (isSecretName(m[1])) reads.push({ index: m.index + m[0].length - m[1].length, name: m[1], fallback: false });
  if (make) {
    for (const m of code.matchAll(/\$\((?:value\s+|or\s+)?([A-Za-z_]\w*)\)/g)) add(m.index, m[1]);
  }
  return reads;
}

// ------------------------------------------------------------------------------------------------------- kinds of files

const PROGRAM = /\.(?:[cm]?[jt]s|gradle|kts|dart|py|rb|pl|swift)$/;
const SHELL = /\.(?:sh|bash|zsh|command)$|(?:^|\/)Containerfile$/;
const MAKE = /(?:^|\/)(?:GNUm|M|m)akefile$|\.mk$/;
const SETTINGS = /\.(?:ya?ml|toml|properties|xcconfig|env)$|(?:^|\/)package\.json$/;

/** What a file is to this policy, or null for one that only the rule `held` looks at. */
export function kindOf(file, head = '') {
  if (file.startsWith('.github/')) return 'workflow';
  if (/\.(?:md|mdx)$/.test(file)) return 'document';
  if (MAKE.test(file)) return 'make';
  if (SHELL.test(file) || /^#!.*\b(?:sh|bash|zsh)\b/.test(head)) return 'shell';
  if (/^#!.*\b(?:node|python\d?|ruby|perl|dart)\b/.test(head)) return 'program';
  if (/\.(?:dart|swift)$/.test(file)) return /(?:^|\/)(?:bin|tool|tools|hook|scripts)\//.test(file) ? 'program' : null;
  if (PROGRAM.test(file)) return 'program';
  return SETTINGS.test(file) ? 'shell' : null;
}
const isTest = (file) => /(?:^|\/)(?:test|tests|integration_test|test-types|fixtures)\/|\.test\.\w+$|_test\.\w+$/.test(file);

/** Lines that are a comment from their beginning become spaces; every position stays. */
function withoutComments(text, kind) {
  const empty = (s) => s.replace(/[^\n]/g, ' ');
  if (kind !== 'program') return text.replace(/^[ \t]*#.*$/gm, empty);
  return text.replace(/^[ \t]*\/\*[\s\S]*?\*\//gm, empty).replace(/^[ \t]*(?:\/\/|#).*$/gm, empty);
}

/** A PEM block with the bytes of a key in it (a marker in code has none after it). */
const KEY_BLOCK = /-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----\s*[A-Za-z0-9+/=]{40,}/g;
/** Throwaway keys of tests: one exact path each. The secret scan has the same files in .gitleaks.toml. */
const TEST_KEY_FILES = new Set(['test-only-ca', 'test-only-leaf', 'test-only-untrusted-ca'].map((n) => `packages/golpo_plugin_host/test/fixtures/tls/${n}.key`));

// ------------------------------------------------------------------------------------------------------------- the checks

function scanCode(code, kind, found) {
  for (const [rule, patterns] of Object.entries(PATTERNS)) for (const [re, what, only] of patterns) if (!only || (only === 'program') === (kind === 'program')) for (const m of code.matchAll(re)) found(rule, m.index + /^\s*/.exec(m[0])[0].length, what, undefined, rule === 'login' && only === 'program' ? ghCommand(m[0]) : undefined);
  const reads = kind === 'program' ? programReads(code, { literals: true }) : shellReads(code, { make: kind === 'make' });
  for (const { index, name, fallback } of reads) {
    found('variable', index, name ?? 'a name put together at run time', name);
    if (fallback) found('inline', index, `a value to fall back on for ${name}`);
  }
}

/** Every key and value of a workflow, comments excluded, with whether GitHub reads it as an expression. */
function* scalars(node, key = '') {
  if (Array.isArray(node)) for (const item of node) yield* scalars(item, key);
  else if (node && typeof node === 'object') {
    for (const [k, v] of Object.entries(node)) {
      yield { text: k, isKey: true };
      yield* scalars(v, k);
    }
  } else yield { text: String(node), key };
}

function scanWorkflow(file, text, found) {
  if (!/\.ya?ml$/.test(file)) return scanCode(withoutComments(text, 'shell'), 'shell', (rule, index, what) => found('workflow', index, what));
  let doc;
  try {
    doc = parseYaml(withoutPrereleaseJob(file, text) ?? text);
  } catch {
    return found('workflow', 0, 'a file that cannot be read safely');
  }
  // the reader gives no line numbers: the first line with the word is named
  const at = (word) => Math.max(0, text.toLowerCase().indexOf(word.toLowerCase()));
  for (const { text: value, isKey } of scalars(doc)) {
    if (isKey && value.toLowerCase() === 'secrets') found('workflow', at('secrets:'), 'secrets');
    const inExpressions = [...value.matchAll(/\$\{\{([\s\S]*?)\}\}/g)].map((m) => m[1]).join('\n');
    if (/\bsecrets\b/i.test(inExpressions) || /\bsecrets\s*(?:\.\s*\w|\[)/i.test(value)) found('workflow', at('secrets'), 'secrets');
    if (/\bgithub\s*(?:\.\s*token\b|\[\s*['"]token)/i.test(value)) found('workflow', at('token'), 'the token of the run');
    for (const m of value.matchAll(/\b[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)*\b/g)) if (isSecretName(m[0])) found('workflow', at(m[0]), m[0]);
    scanCode(withoutComments(value, 'shell'), 'shell', (rule, index, what) => found('workflow', at(value.slice(index).split('\n')[0]), what));
  }
  return undefined;
}

const RELEASE_VARIABLE = /\b(?:GOLPO_(?:RELEASE|SIGN|PUBLISH|WITHDRAW)_\w+|GH_TOKEN|GITHUB_TOKEN|GH_PAT)\b/g;
function scanDocument(file, text, found) {
  if (/^(?:openspec|features)\//.test(file)) return; // plans describe what is forbidden
  for (const m of text.matchAll(/\bsecrets\.[A-Z][A-Z0-9_]+\b/g)) found('document', m.index, 'a secret of a workflow');
  for (const m of text.matchAll(RELEASE_VARIABLE)) if (isSecretName(m[0])) found('document', m.index, m[0]);
  for (const m of text.matchAll(/(?:\/Users\/|\/home\/)(?!Shared\/)[\w.-]+\/[^\s`'"]*\.(?:p12|pfx|jks|keystore|key|p8)\b/g)) found('document', m.index, 'the path of a key');
  if (KEY_GUIDES.includes(file)) return;
  for (const m of text.matchAll(/\bgolpo-(?:open-release\.p12|release\.key|first-party\.key)\b|\/Volumes\/GOLPO-KEYS\b|\$HOME\/golpo-keys\b/g)) found('document', m.index, 'a key file of the owner');
}

/** The findings of one file: [{ file, line, rule, what, name }], before ENTRIES is looked at. */
export function scanFile(file, bytes) {
  const findings = [];
  const seen = new Set();
  const keystore = judge(file, bytes);
  if (keystore) findings.push({ file, line: 1, rule: 'held', what: keystore });
  if (bytes.includes(0)) return findings; // not text
  const text = bytes.toString('utf8');
  const found = (rule, index, what, name, gh) => {
    const line = text.slice(0, index).split('\n').length;
    const id = `${rule} ${line} ${what} ${gh}`;
    if (!seen.has(id)) findings.push({ file, line, rule, what, ...(name === undefined ? {} : { name }), ...(gh === undefined ? {} : { gh }) });
    seen.add(id);
  };
  if (!TEST_KEY_FILES.has(file)) for (const m of text.matchAll(KEY_BLOCK)) found('held', m.index, 'a private key');
  if (OWN_FILES.includes(file)) return findings;
  const kind = kindOf(file, text.slice(0, 80));
  if (kind === 'workflow') scanWorkflow(file, text, found);
  else if (kind === 'document') scanDocument(file, text, found);
  else if (kind && isTest(file)) {
    const code = withoutComments(text, kind);
    scanCode(code, kind, (rule, index, what, name) => {
      if (IN_TESTS.has(rule) && rule !== 'variable') found(rule, index, what, name);
    });
    if (kind === 'program') for (const { index, name } of programReads(code, { literals: false })) found('variable', index, name ?? 'a name put together at run time', name);
  } else if (kind) scanCode(withoutComments(text, kind), kind, found);
  return findings;
}

/** Tracked and new files, without what git ignores; without a git repository (the dev container) every file below the root. */
export function listFiles(root) {
  const git = spawnSync('git', ['-C', root, 'ls-files', '-z', '--cached', '--others', '--exclude-standard'], { encoding: 'utf8', maxBuffer: 1 << 28 });
  let files;
  if (git.status === 0) files = git.stdout.split('\0').filter(Boolean);
  else {
    const skip = new Set(['.git', 'node_modules', '.dart_tool', 'build', 'dist', '.gradle', 'worktrees']);
    const walk = (dir) => readdirSync(dir, { withFileTypes: true }).flatMap((e) => (skip.has(e.name) ? [] : e.isDirectory() ? walk(join(dir, e.name)) : [relative(root, join(dir, e.name))]));
    files = walk(root);
  }
  return [...new Set(files)].filter((f) => lstatSync(join(root, f), { throwIfNoEntry: false })?.isFile()).sort();
}

/** The findings of a repository that no entry covers, and the entries that cover nothing any more. */
export function checkSecrets(root, { entries = ENTRIES, files = listFiles(root) } = {}) {
  const open = [];
  const used = new Set();
  for (const file of files) {
    for (const f of scanFile(file, readFileSync(join(root, file)))) {
      const entry = Object.hasOwn(entries, file) ? entries[file] : undefined;
      if (liftable(f.rule, file)) {
        if (RELEASE_COMMANDS.includes(file)) continue;
        if (f.rule === 'login' && typeof f.gh === 'string' && entry?.gh?.includes(f.gh)) {
          used.add(`${file} ${f.gh}`);
          continue;
        }
        if (f.rule === 'variable' ? entry?.variables?.includes(f.name) : entry?.rules?.includes(f.rule)) {
          used.add(`${file} ${f.rule === 'variable' ? f.name : f.rule}`);
          continue;
        }
      }
      open.push(f);
    }
  }
  for (const [file, { rules = [], variables = [], gh = [], why }] of Object.entries(entries)) {
    const stale = (what) => open.push({ file, line: 0, rule: 'entry', what });
    if (!why) stale('an entry without a reason');
    for (const r of rules) if (!liftable(r, file) || !Object.hasOwn(PATTERNS, r)) stale(`an entry cannot allow "${r}"`);
    for (const x of [...rules, ...variables, ...gh]) if (!used.has(`${file} ${x}`)) stale(`the entry allows ${x}, which the file does not need`);
  }
  return open;
}

export const describe = ({ file, line, rule, what }) => `${file}${line ? `:${line}` : ''}  [${rule}] ${what}`;

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) {
  const root = resolve(process.argv[2] ?? join(dirname(fileURLToPath(import.meta.url)), '../..'));
  if (!existsSync(root)) {
    process.stderr.write('usage: secrets-policy.mjs [repository root]\n');
    process.exit(2);
  }
  const findings = checkSecrets(root);
  for (const f of findings) process.stdout.write(`${describe(f)}\n`);
  process.stdout.write(findings.length ? `secrets-policy: FAIL, ${findings.length} findings (the rules are at the top of tools/release/secrets-policy.mjs)\n` : 'secrets-policy: PASS\n');
  process.exitCode = findings.length ? 1 : 0;
}
