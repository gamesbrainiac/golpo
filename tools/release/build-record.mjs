// What a placeholder build was made from (add-open-distribution task 2.5): BUILD-RECORD.json beside the four APKs.
//
// tools/release/build-android-open.sh notes the source commit before it builds and writes the record after its check
// passed. tools/release/sign-apk.sh signs only files whose SHA-256 is in the record, only when the source was clean
// from start to end, and only while the same commit is checked out, clean. The record says where files came from; it is
// no proof against somebody who can write to this folder (they could write the record too).
//
// CLI (used by build-android-open.sh):
//   node build-record.mjs state --root REPO                        prints `<commit> clean`, `<commit> dirty` or `none dirty`
//   node build-record.mjs write --root REPO --dir DIR --name VERSION_NAME --code VERSION_CODE --started "<state>" [--files A,B]
//   (--files names the files to record instead of the four Android APKs; make-ipa.sh records the one IPA this way)
import { createHash } from 'node:crypto';
import { existsSync, readFileSync, realpathSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { RECORD_NAME, SHIPPED_ABIS, UNIVERSAL, fileName } from './android-open-check.mjs';

export { RECORD_NAME };
export const RECORD_FORMAT = 1;

export const sha256File = (path) => createHash('sha256').update(readFileSync(path)).digest('hex');

const git = (root, args) => spawnSync('git', ['-C', root, ...args], { encoding: 'utf8', maxBuffer: 1 << 26 });

/** { commit, clean, changes }: the checked-out commit (null without one) and the changed or untracked paths. */
export function sourceState(root) {
  const head = git(root, ['rev-parse', '--verify', '--quiet', 'HEAD']);
  const commit = head.status === 0 && /^[0-9a-f]{40,64}$/.test(head.stdout.trim()) ? head.stdout.trim() : null;
  const status = git(root, ['status', '--porcelain', '--untracked-files=normal']);
  const changes = status.status === 0 ? status.stdout.split('\n').filter(Boolean).map((l) => l.slice(3)) : ['(git status failed)'];
  return { commit, clean: commit !== null && changes.length === 0, changes };
}

const stateText = (s) => `${s.commit ?? 'none'} ${s.clean ? 'clean' : 'dirty'}`;

/**
 * Writes the record; `started` is the state text from before the build. `fileNames` (default: the four placeholder APKs)
 * are the files of `dir` to record. Returns the record.
 */
export function writeRecord({ root, dir, name, code, started, fileNames = [UNIVERSAL, ...SHIPPED_ABIS].map((abi) => fileName(name, abi)) }) {
  const now = sourceState(root);
  const files = {};
  for (const file of fileNames) files[file] = sha256File(join(dir, file));
  const record = {
    format: RECORD_FORMAT,
    versionName: name,
    versionCode: Number(code),
    commit: now.commit,
    // clean only when the source was clean before AND after, at one commit
    clean: now.clean && stateText(now) === started,
    files,
  };
  writeFileSync(join(dir, RECORD_NAME), `${JSON.stringify(record, null, 2)}\n`);
  return record;
}

/** Reads the record: { record } or { problem }. */
export function readRecord(dir) {
  const path = join(dir, RECORD_NAME);
  if (!existsSync(path)) return { problem: `${path} does not exist: there is no placeholder build with a record of its source here` };
  let record;
  try {
    record = JSON.parse(readFileSync(path, 'utf8'));
  } catch {
    return { problem: `${path} is not readable JSON` };
  }
  const isObject = record !== null && typeof record === 'object' && record.files !== null && typeof record.files === 'object';
  if (!isObject || record.format !== RECORD_FORMAT) return { problem: `${path} is not a build record of format ${RECORD_FORMAT}` };
  return { record };
}

function main([command, ...argv]) {
  const opts = {};
  for (let i = 0; i < argv.length; i += 2) opts[argv[i].replace(/^--/, '')] = argv[i + 1];
  const need = { state: ['root'], write: ['root', 'dir', 'name', 'code', 'started'] }[command];
  if (!need || need.some((k) => !opts[k])) {
    process.stderr.write('usage: build-record.mjs state --root REPO | write --root REPO --dir DIR --name NAME --code CODE --started STATE\n');
    return 2;
  }
  const root = resolve(opts.root);
  if (command === 'state') {
    process.stdout.write(`${stateText(sourceState(root))}\n`);
    return 0;
  }
  const { files, ...rest } = opts;
  const record = writeRecord({ ...rest, root, dir: resolve(opts.dir), ...(files ? { fileNames: files.split(',') } : {}) });
  process.stdout.write(record.clean
    ? `build-record: ${RECORD_NAME} written (source commit ${record.commit}, clean)\n`
    : `build-record: ${RECORD_NAME} written; the source had uncommitted changes or changed during the build, so this build can be tried but NOT signed for a release\n`);
  return 0;
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) process.exit(main(process.argv.slice(2)));
