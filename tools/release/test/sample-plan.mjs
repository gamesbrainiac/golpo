// A practice dry run for `make docs-check` (docs/releasing.md): the steps `notes`, `build` and `plan` of `make release-prepare`
// on the release test fixture, as a dry run. A throwaway git repository stands in for the checkout, stand-in stages write made-up
// files instead of building, and the notes are a practice file in the form that the check wants. Nothing is built, signed,
// tagged, published or sent anywhere, and no key or token is used. Prints what the command prints, and removes its folders.
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { join } from 'node:path';
import { createBuildStep } from '../build-step.mjs';
import { NOTES_STEP, createPlanStep } from '../plan-step.mjs';
import { runPrepare } from '../prepare.mjs';
import { TOOLS, createBuildRepo, standInStages } from './build-step-fixture.mjs';

const repo = createBuildRepo();
try {
  const body = '## What is new\n\n- Practice notes for a dry run. They are never published.\n';
  const notes = join(repo.base, 'notes.md');
  writeFileSync(notes, `<!-- golpo-release-notes status=approved sha256=${createHash('sha256').update(body, 'utf8').digest('hex')} -->\n${body}`);
  const build = createBuildStep({
    buildDir: repo.buildDir,
    stages: standInStages({ log: join(repo.base, 'stages.log') }),
    readTools: () => TOOLS,
    checkComponents: () => [],
    now: () => new Date('2027-01-15T09:30:00Z'),
    random: '1a2b3c4d',
    scanNeedles: [],
  });
  const result = await runPrepare({ root: repo.root, tag: 'v1.4.0', dryRun: true, notesFile: notes, io: { write: (t) => process.stdout.write(t) }, steps: [NOTES_STEP, build, createPlanStep({ now: () => new Date('2027-01-15T10:00:00Z') })] });
  process.exitCode = result.ok ? 0 : 1;
} finally {
  repo.cleanup();
}
