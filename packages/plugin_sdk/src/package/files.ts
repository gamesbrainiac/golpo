// File helpers for pack, verify and sign: bounded reads that refuse symbolic links, and atomic writes.
import {
  closeSync,
  constants,
  fstatSync,
  fsyncSync,
  lstatSync,
  openSync,
  readSync,
  renameSync,
  unlinkSync,
  writeSync,
} from 'node:fs';
import { randomBytes } from 'node:crypto';
import { basename, dirname, join } from 'node:path';
import { makeError, type PackageError } from '../manifest/errors.js';

/** A problem with a file on disk, carrying the app's error to report. */
export class FileProblem extends Error {
  override readonly name = 'FileProblem';
  constructor(readonly error: PackageError) {
    super(`${error.code}: ${error.detail}`);
  }
}

const errno = (e: unknown): string => {
  const code = (e as { code?: unknown }).code;
  return typeof code === 'string' ? code : 'error';
};

/**
 * Reads the regular file at `path`, at most `limit` bytes: a symbolic link (unless `followLinks`), a
 * non-file or a file over the limit is refused (the file is opened without following links and its size is checked
 * on the open handle, so it cannot change between the check and the read). Returns undefined when
 * the file does not exist. `field` names the file in errors.
 */
export function readRegularFile(path: string, limit: number, field: string, followLinks = false): Buffer | undefined {
  let fd: number;
  try {
    if (!followLinks && lstatSync(path).isSymbolicLink()) {
      throw new FileProblem(makeError('package.unsafe-path', { field, detail: `${field} is a symbolic link, which a package cannot hold` }));
    }
    fd = openSync(path, constants.O_RDONLY | (followLinks ? 0 : (constants.O_NOFOLLOW ?? 0)));
  } catch (e) {
    if (e instanceof FileProblem) throw e;
    if (errno(e) === 'ENOENT') return undefined;
    throw new FileProblem(makeError('package.unreadable', { field, detail: `cannot read ${field} (${errno(e)})` }));
  }
  try {
    const stat = fstatSync(fd);
    if (!stat.isFile()) throw new FileProblem(makeError('package.unreadable', { field, detail: `${field} is not a regular file` }));
    if (stat.size > limit) {
      throw new FileProblem(makeError('package.too-large', { field, detail: `${field} is ${stat.size} bytes, limit is ${limit}` }));
    }
    const buffer = Buffer.alloc(limit + 1);
    let length = 0;
    while (length < buffer.length) {
      const n = readSync(fd, buffer, length, buffer.length - length, null);
      if (n === 0) break;
      length += n;
    }
    if (length > limit) {
      throw new FileProblem(makeError('package.too-large', { field, detail: `${field} grew past ${limit} bytes while it was read` }));
    }
    return buffer.subarray(0, length);
  } catch (e) {
    if (e instanceof FileProblem) throw e;
    throw new FileProblem(makeError('package.unreadable', { field, detail: `cannot read ${field} (${errno(e)})` }));
  } finally {
    closeSync(fd);
  }
}

/**
 * Writes `data` to `path` atomically: a temporary file in the same directory, flushed, then
 * renamed over the target. On any failure the temporary file is removed and the target is left
 * as it was. Refuses to replace anything that is not a regular file (a symbolic link, a directory).
 */
export function writeFileAtomic(path: string, data: Uint8Array, mode = 0o644): void {
  try {
    const existing = lstatSync(path);
    if (!existing.isFile()) {
      throw new FileProblem(makeError('package.unreadable', { detail: `${basename(path)} exists and is not a regular file` }));
    }
  } catch (e) {
    if (e instanceof FileProblem) throw e;
    if (errno(e) !== 'ENOENT') throw new FileProblem(makeError('package.unreadable', { detail: `cannot write ${basename(path)} (${errno(e)})` }));
  }
  const temp = join(dirname(path), `.${basename(path)}.${randomBytes(6).toString('hex')}.tmp`);
  let fd: number | undefined;
  try {
    fd = openSync(temp, constants.O_WRONLY | constants.O_CREAT | constants.O_EXCL | (constants.O_NOFOLLOW ?? 0), mode);
    let offset = 0;
    while (offset < data.length) offset += writeSync(fd, data, offset, data.length - offset);
    fsyncSync(fd);
    closeSync(fd);
    fd = undefined;
    renameSync(temp, path);
  } catch (e) {
    if (fd !== undefined) closeSync(fd);
    try {
      unlinkSync(temp);
    } catch {
      // Nothing more can be done; the original failure is reported.
    }
    throw new FileProblem(makeError('package.unreadable', { detail: `cannot write ${basename(path)} (${errno(e)})` }));
  }
}
