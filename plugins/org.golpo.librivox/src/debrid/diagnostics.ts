// The detail lines of a failed debrid download (DBR-604). The host writes one activity-log line for every failed
// `getDownload` with the plugin's own message; the lines written here come just before that and say what the provider
// offered or answered, so a failure can be understood without the key, a link or a request URL.
//
// Rules, kept by construction: every field is a number, a boolean, or a short text that passed a character filter here;
// nothing is built from a URL, a header, a body, an id, an account value or a provider text. File names are only the
// names archive.org gave for the item the listener asked for. One line per failure, never one per poll (a poll that
// is still preparing writes nothing). `host.log.warn` accepts a message up to 2000 characters and fields up to 4000.
import type { DebridProvider, ProviderFile } from './provider.js';

const MAX_EXTENSIONS = 6;
const MAX_NAME_CHARS = 80;
const MAX_STATE_CHARS = 40;

/** The extensions of the files, lower case, distinct, at most 6, each 1 to 8 letters or digits (else `other`). */
export function extensionsOf(files: readonly ProviderFile[]): string[] {
  const seen = new Set<string>();
  for (const f of files) {
    const match = /\.([A-Za-z0-9]{1,8})$/.exec(f.name);
    seen.add(match?.[1] === undefined ? 'other' : match[1].toLowerCase());
    if (seen.size >= MAX_EXTENSIONS) break;
  }
  return [...seen].sort();
}

/** What the provider offered: file count, whether it is one archive, and the extensions. No names. */
export function offerOf(files: readonly ProviderFile[]): { offered: number; singleArchive: boolean; extensions: string[] } {
  const archive = /\.(zip|rar|7z|tar|tgz|tar\.gz)$/i;
  return { offered: files.length, singleArchive: files.length === 1 && archive.test(files[0]?.name ?? ''), extensions: extensionsOf(files) };
}

/** A file name archive.org gave, cut to 80 characters and limited to plain file-name characters. */
export function shortName(name: string): string {
  return name.replace(/[^A-Za-z0-9._ -]/g, '_').slice(0, MAX_NAME_CHARS);
}

/** A provider's error code or state word, only when it looks like one (letters, digits, `_`, space, `-`), else `undefined`. */
export function cleanWord(value: unknown): string | undefined {
  if (typeof value !== 'string') return undefined;
  const text = value.trim();
  return /^[A-Za-z0-9_ ()-]{1,40}$/.test(text) ? text.slice(0, MAX_STATE_CHARS) : undefined;
}

/** The whole percent 0 to 100, or `undefined`. */
export function wholePercent(percent: number | undefined): number | undefined {
  return percent === undefined || !Number.isFinite(percent) ? undefined : Math.round(Math.min(Math.max(percent, 0), 100));
}

/** One warning line before a provider failure. `fields` are the already-filtered values above. */
export function logFailure(provider: DebridProvider['id'], message: string, fields: Record<string, string | number | boolean | string[] | undefined> = {}): void {
  const kept: Record<string, string | number | boolean | string[]> = { provider };
  for (const [name, value] of Object.entries(fields)) if (value !== undefined) kept[name] = value;
  host.log.warn(message, kept);
}

/** A provider's answer that is not a success: the HTTP status and the provider's own error code, never a URL. */
export function logAnswer(provider: DebridProvider['id'], status: number, code: unknown, what = 'the provider answered with an error'): void {
  logFailure(provider, what, { status, code: cleanWord(code) });
}
