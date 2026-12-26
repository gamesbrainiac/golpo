// The two steps between the Xcode build and the checks of `make release-ios-open` (add-open-distribution task 3.2),
// run by tools/release/make-ipa.sh on a COPY of the built Runner.app (never on the build folder itself):
//
//   node make-ipa.mjs prepare --app DIR
//     takes everything out of the copy that is signing or comes from this Mac, and says what it did:
//       1. `strip -S` on the app's and the extension's executable: removes the linker's debug map, which holds the paths of
//          the build folder, the package cache and the source folders of this Mac (about 40 of them);
//       2. deletes every `_CodeSignature` folder (the frameworks come with one: the engine's is ad hoc, Xcode's own is ad hoc
//          too; AltStore and SideStore sign again and never read them);
//       3. `codesign --remove-signature` on every Mach-O that carries a signature other than the linker's own ad hoc one.
//     `codesign --remove-signature` uses no identity and no keychain; it only takes a signature away.
//   node make-ipa.mjs pack --app DIR --out FILE
//     writes FILE: `Payload/Runner.app` in a reproducible zip (tools/release/ipa-zip.mjs).
//
// Neither step signs anything. Exit 0 / 1 (a tool failed) / 2 (usage).
import { existsSync, readFileSync, readdirSync, realpathSync, rmSync, writeFileSync, lstatSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { looksLikeMachO, parsePlist, readMachO } from './ipa-formats.mjs';
import { APP_NAME, EXTENSION_DIR } from './ipa-check.mjs';
import { packApp } from './ipa-zip.mjs';

const run = (tool, args) => spawnSync(tool, args, { encoding: 'utf8' });

function walk(dir, visit) {
  for (const name of readdirSync(dir)) {
    const full = join(dir, name);
    const stat = lstatSync(full);
    if (stat.isSymbolicLink()) continue;
    if (stat.isDirectory()) {
      if (visit(full, true) !== false) walk(full, visit);
    } else if (stat.isFile()) {
      visit(full, false);
    }
  }
}

/** True when a slice's signature is the linker's own (or there is none): nothing to remove. */
const harmless = (slice) => {
  const sig = slice.signature;
  return !sig || (!sig.problem && sig.adhoc && sig.linkerSigned && !sig.cms && !sig.teamId && !sig.entitlements);
};

export function prepare(app, { say = (t) => process.stdout.write(`${t}\n`) } = {}) {
  const failures = [];
  const executables = [];
  for (const plist of ['Info.plist', `PlugIns/${EXTENSION_DIR}/Info.plist`]) {
    const path = join(app, plist);
    if (!existsSync(path)) continue;
    const exe = parsePlist(readFileSync(path)).CFBundleExecutable;
    if (exe) executables.push(join(app, plist.replace(/Info\.plist$/, ''), exe));
  }
  for (const exe of executables) {
    const r = run('strip', ['-S', exe]);
    if (r.status !== 0) failures.push(`strip -S ${exe} failed: ${r.stderr || r.stdout}`);
    else say(`  stripped the debug map of ${exe.slice(app.length + 1)}`);
  }
  const folders = [];
  const signed = [];
  walk(app, (path, isDirectory) => {
    if (isDirectory) {
      if (path.endsWith('/_CodeSignature')) {
        folders.push(path);
        return false;
      }
      return true;
    }
    const data = readFileSync(path);
    if (looksLikeMachO(data)) {
      try {
        if (!readMachO(data).every(harmless)) signed.push(path);
      } catch {
        // an unreadable Mach-O is for the check to report
      }
    }
    return true;
  });
  for (const path of signed) {
    const r = run('codesign', ['--remove-signature', path]);
    if (r.status !== 0) failures.push(`codesign --remove-signature ${path} failed: ${r.stderr || r.stdout}`);
    else say(`  removed the signature of ${path.slice(app.length + 1)}`);
  }
  for (const path of folders) {
    rmSync(path, { recursive: true, force: true });
    say(`  deleted ${path.slice(app.length + 1)}`);
  }
  return failures;
}

function main([command, ...argv]) {
  const opts = {};
  for (let i = 0; i < argv.length; i += 2) opts[argv[i].replace(/^--/, '')] = argv[i + 1];
  if (!['prepare', 'pack'].includes(command) || !opts.app || (command === 'pack' && !opts.out)) {
    process.stderr.write('usage: make-ipa.mjs prepare --app DIR | pack --app DIR --out FILE\n');
    return 2;
  }
  const app = resolve(opts.app);
  if (!existsSync(join(app, 'Info.plist'))) {
    process.stderr.write(`make-ipa: ${app} is not an app folder (no Info.plist)\n`);
    return 1;
  }
  if (command === 'prepare') {
    const failures = prepare(app);
    for (const f of failures) process.stderr.write(`make-ipa: ${f}\n`);
    return failures.length ? 1 : 0;
  }
  writeFileSync(resolve(opts.out), packApp(app, APP_NAME));
  return 0;
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) process.exit(main(process.argv.slice(2)));
