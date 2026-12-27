// The voice of the journey `listening` (locate-by-listening design D11): the Mac reads the journey's own story, one
// WAV file for each chapter, at the start of the run. The files go into the fixtures of this run and are never
// committed; nothing is downloaded, the voice is part of macOS.
//
// SPEECH_DATA=1 adds an empty file that lets the journey load the system's language data into the simulator of this run.
//
// For the tests: E2E_SAY (a program in place of `say`).
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { repoRoot } from '../e2e-android/fixtures.mjs';
import { E2eError, run } from '../e2e-android/runner.mjs';

const FOLDER = 'packages/golpo_core/test/fixtures/listening';
const VOICE = 'Samantha';

/** Answers { path in the fixtures: file } for the spoken chapters, written into the folder `out`. */
export async function makeSpeech(out, signal) {
  mkdirSync(out, { recursive: true });
  const chapters = readFileSync(join(repoRoot, FOLDER, 'journey.txt'), 'utf8').split(/^(?=Chapter \d+$)/m).filter((c) => c.trim());
  const files = {};
  for (const [i, chapter] of chapters.entries()) {
    const text = join(out, `speech-${i + 1}.txt`);
    const file = join(out, `speech-${i + 1}.wav`);
    writeFileSync(text, chapter);
    const said = await run(process.env.E2E_SAY ?? 'say', ['-v', VOICE, '-r', '170', '-f', text, '-o', file, '--file-format=WAVE', '--data-format=LEI16@16000'], { signal, timeout: 120_000 });
    if (said.status !== 0) throw new E2eError(`the Mac's voice "${VOICE}" could not read the text of the journey listening: ${said.timedOut ? 'no end after 2 minutes' : said.stderr.trim()}`);
    files[`${FOLDER}/speech-${i + 1}.wav`] = file;
  }
  if (process.env.SPEECH_DATA === '1') {
    const wanted = join(out, 'speech-data');
    writeFileSync(wanted, '');
    files[`${FOLDER}/speech-data`] = wanted;
  }
  return files;
}
