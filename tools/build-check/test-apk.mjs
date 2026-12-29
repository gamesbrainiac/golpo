// Checks a finished TEST APK, the optimised profile build of one edition (bootstrap-foundation 7.31), with the checks of
// `make build-check` and the full development-trust scan (verify.mjs). `make build-android-open-test` runs it on what it built;
// run it by hand on a file downloaded from the GitHub job `apk` before that file is installed anywhere:
//
//   node tools/build-check/test-apk.mjs <file.apk> <store|open>     from a checkout of the commit the file was built from
//
// The bundled plugins are compared with the committed ones, so another commit's file can fail there.
// Exit 0: every check passed; 1: a problem, each on its own line; 2: wrong usage.
import { realpathSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { LABELS, verifyAndroid } from './verify.mjs';

/** Returns the exit code. `out` receives every line; `root` is the checkout to compare with. */
export function main(argv, { out = (line) => process.stdout.write(`${line}\n`), root = join(dirname(fileURLToPath(import.meta.url)), '../..'), env = process.env } = {}) {
  const [apk, flavour] = argv;
  if (argv.length !== 2 || !Object.hasOwn(LABELS, flavour)) {
    out(`usage: node tools/build-check/test-apk.mjs <file.apk> <${Object.keys(LABELS).join('|')}>`);
    return 2;
  }
  const r = verifyAndroid({ apk: resolve(apk), flavour, root: resolve(root), env, profile: true });
  for (const n of r.notes) out(`test apk: ${n}`);
  for (const p of r.problems) out(`test apk: PROBLEM: ${p}`);
  out(`test apk: ${r.problems.length ? 'FAIL' : 'PASS'} ${apk}`);
  return r.problems.length ? 1 : 0;
}

// realpath: behind a symbolic link the two names differ, and the check would end with 0 without having looked at anything.
if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) process.exitCode = main(process.argv.slice(2));
