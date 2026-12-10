import { describeFile, generateMp3 } from './audio.ts';
import type { FileInfo, Quality } from './audio.ts';
import { generateCover } from './cover.ts';
import type { CatalogueTitle } from '../state/catalogue-seed.ts';

/** Length of every title's unauthenticated sample clip (the spec allows at most 60 seconds). */
export const SAMPLE_SECONDS = 10;

/**
 * The files of the catalogue, generated on demand from the seed (nothing is committed or written to
 * disk). Output depends only on the title's seed fields, so bytes and hashes are the same in every
 * process and after every reset. Later tasks (licence and downloads) encrypt `chapterAudio` per purchase.
 */
export function chapterAudio(title: CatalogueTitle, index: number, quality: Quality): Buffer {
  const chapter = title.chapters[index];
  if (!chapter) throw new RangeError(`title ${title.id} has no chapter ${index}`);
  return generateMp3(quality, chapter.durationSeconds, `${title.title} - ${chapter.title} (${quality})`);
}

export function sampleAudio(title: CatalogueTitle): Buffer {
  return generateMp3('standard', SAMPLE_SECONDS, `${title.title} - sample`);
}

export function coverImage(title: CatalogueTitle): Buffer {
  return generateCover(title.id);
}

const infoCache = new Map<string, FileInfo>();

/** Size and SHA-256 of a generated file; computed once per distinct input and remembered. */
export function chapterInfo(title: CatalogueTitle, index: number, quality: Quality): FileInfo {
  const chapter = title.chapters[index];
  const key = `${title.id}|${title.title}|${index}|${chapter?.title}|${chapter?.durationSeconds}|${quality}`;
  let info = infoCache.get(key);
  if (!info) {
    info = describeFile(chapterAudio(title, index, quality));
    infoCache.set(key, info);
  }
  return info;
}

export function sampleInfo(title: CatalogueTitle): FileInfo {
  const key = `${title.id}|${title.title}|sample`;
  let info = infoCache.get(key);
  if (!info) {
    info = describeFile(sampleAudio(title));
    infoCache.set(key, info);
  }
  return info;
}
