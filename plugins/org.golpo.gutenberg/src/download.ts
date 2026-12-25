// Gutenberg file URLs and the identifying User-Agent (design D13, task 4.9). Pure: no request, no storage.
// The patterns were observed by hand and are recorded in FILE-HOSTS.md; every file is on www.gutenberg.org
// (the /ebooks/ form redirects to /cache/epub/ on the same host).
import type { TextDownloadFile, TextFormat } from '@golpoaudio/plugin-sdk/contracts';

/** The plugin version in the User-Agent. Keep equal to `version` in manifest.json (a test checks it). */
export const PLUGIN_VERSION = '0.1.0';

export function userAgent(contact: string): string {
  return `Golpo/${PLUGIN_VERSION} (plugin org.golpo.gutenberg; +${contact})`;
}

/** The suffix of the file name for each offered format, or undefined for a format Gutenberg is not offered in. */
function suffixOf(format: TextFormat, withoutImages: boolean): string | undefined {
  switch (format) {
    case 'epub':
      return withoutImages ? 'epub.noimages' : 'epub3.images';
    case 'mobi':
      return 'kindle.images';
    case 'txt':
      return 'txt.utf-8';
    default:
      return undefined;
  }
}

/** One file: no size (the catalogue states none), no checksum, a User-Agent header. */
export function downloadFile(id: string, format: TextFormat, withoutImages: boolean, contact: string): TextDownloadFile | undefined {
  const suffix = suffixOf(format, withoutImages);
  if (suffix === undefined || !/^[1-9][0-9]{0,8}$/.test(id)) return undefined;
  return { url: `https://www.gutenberg.org/ebooks/${id}.${suffix}`, headers: { 'User-Agent': userAgent(contact) } };
}
