// Signing the first-party plugins (add-reference-plugins task 2.11) in a throwaway copy of the repository: the real scripts,
// plugins and SDK, a THROWAWAY key made by the real command with a random passphrase, and that key's public half in the
// copy's first_party_keys.json. Nothing of the real repository is written, and the key is deleted with the folder.
//
//   node first-party-fixture.mjs DIR     does all the owner's steps in the empty folder DIR and leaves the result there
//     (packages/golpo_plugin_host/test/install/first_party_signing_test.dart gives it to the real installer)
import { chmodSync, cpSync, mkdirSync, readFileSync, renameSync, symlinkSync, writeFileSync } from 'node:fs';
import { createPrivateKey } from 'node:crypto';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { APP_KEYS_FILE, NEVER_RELEASED_FILE, OPEN_ONLY_FILE, RELEASE_DIR, TEST_KEYS_FILE, writeStoreLists } from '../first-party-packages.mjs';
import { REAL_ROOT } from './android-open-fixture.mjs';
import { git, randomPassword } from './sign-apk-fixture.mjs';

/** In the open edition only. */
export const AUDNEXUS = 'org.golpo.audnexus';
/** The plugins of a finished version of both editions, and of the open one. */
export const STORE_PLUGINS = ['org.golpo.librivox', 'org.golpo.openlibrary'];
export const PLUGINS = [...STORE_PLUGINS, AUDNEXUS];
/** In development bundles only, by the fixed rule. */
export const GUTENBERG = 'org.golpo.gutenberg';
export const SIGNED = 'build/first-party';
export const POLICY_FILE = 'plugins/org.golpo.gutenberg/POLICY.md';
export const REVOKED_FILE = 'packages/golpo_plugin_host/assets/trust/revoked.json';

/** The copy, still with the TEST ONLY key: { base, root, tmp, keys, calls() }. `base` must be an empty folder. */
export function createFirstPartyFixture(base) {
  const f = { base, root: join(base, 'repo'), tmp: join(base, 'tmp'), keys: join(base, 'keys') };
  mkdirSync(f.tmp);
  mkdirSync(f.keys, { mode: 0o700 });
  const copy = (path, filter) => cpSync(join(REAL_ROOT, path), join(f.root, path), { recursive: true, filter });
  copy('Makefile');
  copy('tools', (p) => !/\/(node_modules|test|build)$/.test(p) && !p.includes('/tools/mock-store'));
  copy('packages/golpo_plugin_host/assets');
  copy(TEST_KEYS_FILE);
  copy(NEVER_RELEASED_FILE);
  copy(OPEN_ONLY_FILE);
  copy('app/assets/plugins');
  // no plugin is signed yet, also when the owner has signed those of the real repository
  mkdirSync(join(f.root, RELEASE_DIR), { recursive: true });
  writeFileSync(join(f.root, RELEASE_DIR, 'index.json'), `${JSON.stringify({ format: 'golpo-bundled-plugins', version: 1, plugins: [] }, null, 2)}\n`);
  writeStoreLists(f.root);
  for (const id of [...PLUGINS, GUTENBERG]) {
    for (const name of ['manifest.json', 'icon.svg', 'src']) copy(`plugins/${id}/${name}`);
    symlinkSync(join(REAL_ROOT, 'plugins', id, 'node_modules'), join(f.root, 'plugins', id, 'node_modules'));
  }
  // the most that could speak for Project Gutenberg: a real contact, and an owner's review of today that names it
  copy(POLICY_FILE);
  const contact = 'https://github.com/gamesbrainiac/golpo';
  const edit = (file, from, to) => writeFileSync(join(f.root, file), readFileSync(join(f.root, file), 'utf8').replace(from, to));
  edit(`plugins/${GUTENBERG}/src/contact.ts`, /^export const CONTACT\s*=.*$/m, `export const CONTACT = '${contact}';`);
  edit(POLICY_FILE, /^Date:.*$/m, `Date: ${new Date().toISOString().slice(0, 10)}\nContact: ${contact}`);
  // every test starts from the TEST ONLY key, also when the real repository holds the owner's
  const testKey = JSON.parse(readFileSync(join(REAL_ROOT, TEST_KEYS_FILE), 'utf8')).keys[0].keyId;
  writeFileSync(join(f.root, APP_KEYS_FILE), `{"format": "golpo-first-party-keys", "version": 1, "keys": ["${testKey}"]}\n`);
  symlinkSync(join(REAL_ROOT, 'packages/plugin_sdk'), join(f.root, 'packages/plugin_sdk'));
  // the one program that the command starts: its arguments and environment are written down, then the real one runs
  f.log = join(base, 'calls.jsonl');
  writeFileSync(f.log, '');
  const bundler = join(f.root, 'tools/bundle-plugins.sh');
  renameSync(bundler, join(f.root, 'tools/bundle-plugins-real.sh'));
  writeFileSync(bundler, `#!/bin/sh\n"${process.execPath}" -e 'require("fs").appendFileSync(process.argv[1], JSON.stringify({ args: process.argv.slice(3), env: process.env }) + "\\n")' "${f.log}" -- "$@"\nexec "$(dirname "$0")/bundle-plugins-real.sh" "$@"\n`);
  chmodSync(bundler, 0o755);
  f.calls = () => readFileSync(f.log, 'utf8').split('\n').filter(Boolean).map((l) => JSON.parse(l));
  writeFileSync(join(f.root, '.gitignore'), 'build/\nnode_modules\n');
  git(f, 'init', '-q');
  git(f, 'add', '-A');
  git(f, 'commit', '-q', '-m', 'fixture');
  f.env = { ...process.env, TMPDIR: f.tmp };
  for (const name of ['MAKEFLAGS', 'MFLAGS', 'MAKELEVEL', 'GOLPO_BUNDLE_OUT_DIR', 'GOLPO_BUNDLE_KEY_IS_PRODUCTION', 'GOLPO_TODAY', 'RELEASE']) delete f.env[name];
  return f;
}

const finish = (r) => ({ code: r.status, out: r.stdout + r.stderr, stdout: r.stdout });
export const runMake = (f, ...args) => finish(spawnSync('make', args, { cwd: f.root, encoding: 'utf8', env: f.env, input: '' }));
/** Runs sign-first-party.sh with `lines` on standard input. */
export const runTool = (f, args, lines = [], env = {}) => finish(spawnSync('bash', [join(f.root, 'tools/release/sign-first-party.sh'), ...args, '--passphrase-stdin'], { cwd: f.root, encoding: 'utf8', env: { ...f.env, ...env }, input: lines.map((l) => `${l}\n`).join('') }));
/** `make sign-first-party KEY=...` as the tests can run it: with the passphrase on standard input. */
export const runSignPlugins = (f, key, { passphrase = key.passphrase, dryRun = false } = {}) => runTool(f, ['sign'], [passphrase], { GOLPO_SIGN_KEY: key.file, ...(dryRun && { GOLPO_SIGN_DRY_RUN: '1' }) });

export const must = (r) => {
  if (r.code !== 0) throw new Error(r.out);
  return r;
};

/** A throwaway key by the real command: { file, passphrase, keyId, out }. */
export function newKey(f, name) {
  const key = { file: join(f.keys, name), passphrase: randomPassword() };
  const r = must(runTool(f, ['new-key', '--key', key.file], [key.passphrase, key.passphrase]));
  return { ...key, out: r.out, keyId: /ed25519:[A-Za-z0-9_-]{43}/.exec(r.out)[0] };
}

/** The owner's step "Put the public half into the app" and the revocation list after it. */
export function putIntoApp(f, key) {
  writeFileSync(join(f.root, APP_KEYS_FILE), must(runTool(f, ['app-key', '--key', key.file], [key.passphrase])).stdout);
  must(runTool(f, ['revocations', '--key', key.file], [key.passphrase]));
}

/** What only the private key, its passphrase or its file hold, in the forms they could leak in. */
export function secretNeedles({ file, passphrase }) {
  const text = readFileSync(file, 'utf8');
  const key = createPrivateKey({ key: text, passphrase });
  const seed = Buffer.from(key.export({ format: 'jwk' }).d, 'base64url');
  const plain = ['base64', 'base64url', 'hex'].map((form) => [`private key (${form})`, Buffer.from(seed.toString(form).replace(/=+$/, ''))]);
  return [['private key (bytes)', seed], ...plain, ['private key (PEM)', Buffer.from(key.export({ format: 'pem', type: 'pkcs8' }).split('\n')[1])], ['passphrase', Buffer.from(passphrase)], ['key file', Buffer.from(text.split('\n')[3])]];
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const f = createFirstPartyFixture(process.argv[2]);
  const key = newKey(f, 'throwaway.key');
  putIntoApp(f, key);
  must(runSignPlugins(f, key));
  must(runMake(f, 'bundle-plugins', 'RELEASE=1'));
}
