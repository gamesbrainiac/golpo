// The `sh run` samples of the "Publishing as two plain files" section of guides/publishing.md (REF-727). The page is the
// only copy of the commands and of their output: this test reads both FROM the page (the tutorial runner's extraction and
// comparison, src/docs/walkthrough.ts), runs the commands offline in a temporary plugin project and fails when the output
// differs. Only that section is run: the page's other `sh run` blocks are not part of this test.
import { spawnSync } from 'node:child_process';
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { delimiter, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { compareTutorialOutput, extractTutorialSteps } from '../src/docs/walkthrough.js';

const packageRoot = fileURLToPath(new URL('..', import.meta.url));
const page = resolve(packageRoot, '../../docs/plugins/guides/publishing.md');
const HEADING = '## Publishing as two plain files';

function sectionOf(markdown: string): string {
  const start = markdown.indexOf(`\n${HEADING}\n`);
  if (start < 0) throw new Error(`guides/publishing.md has no "${HEADING}" section`);
  const next = markdown.indexOf('\n## ', start + HEADING.length + 2);
  return markdown.slice(start + 1, next < 0 ? undefined : next);
}

let root: string;
let work: string;
let env: NodeJS.ProcessEnv;

const cli = (args: string[], cwd: string) => spawnSync('golpo-plugin', args, { cwd, env, encoding: 'utf8' });

beforeAll(() => {
  root = realpathSync(mkdtempSync(join(tmpdir(), 'golpo-publishing-docs-')));
  const bin = join(root, 'bin');
  mkdirSync(bin);
  const shim = join(bin, 'golpo-plugin');
  writeFileSync(shim, `#!/bin/sh\nexec '${process.execPath}' '${join(packageRoot, 'bin', 'golpo-plugin.js')}' "$@"\n`);
  chmodSync(shim, 0o755);
  env = { ...process.env, PATH: `${bin}${delimiter}${process.env.PATH ?? ''}`, npm_config_offline: 'true' };
  delete env.GOLPO_PLUGIN_KEY;
  // The state the section starts from: a built plugin project and the key of the signing section.
  for (const [args, cwd] of [
    [['init', 'books', '--id', 'org.example.books', '--name', 'Example Books'], root],
    [['build'], join(root, 'books')],
    [['keygen', '--out', 'publisher.key'], join(root, 'books')],
  ] as const) {
    const done = cli([...args], cwd);
    if (done.status !== 0) throw new Error(`setup ${args.join(' ')} exited ${done.status}: ${done.stdout}${done.stderr}`);
  }
  work = join(root, 'books');
});

afterAll(() => {
  rmSync(root, { recursive: true, force: true });
});

describe('guides/publishing.md, "Publishing as two plain files"', () => {
  const steps = extractTutorialSteps(sectionOf(readFileSync(page, 'utf8')));

  it('has the pack --unpacked and verify samples', () => {
    const all = steps.flatMap((s) => s.commands.map((c) => c.text));
    expect(all.some((c) => /^golpo-plugin pack --unpacked .*--out /.test(c))).toBe(true);
    expect(all.some((c) => /^golpo-plugin pack --unpacked .*--sign /.test(c))).toBe(true);
    expect(all.some((c) => /^golpo-plugin verify .*unpacked$/.test(c))).toBe(true);
  });

  it('runs every sh run block offline and prints the output the page shows', () => {
    for (const step of steps) {
      let printed = '';
      for (const { text } of step.commands) {
        const result = spawnSync('/bin/sh', ['-c', `exec 2>&1; ${text}`], { cwd: work, env, encoding: 'utf8' });
        expect(result.status, `${text} (page line ${step.line}): ${result.stdout}`).toBe(0);
        printed += result.stdout;
      }
      const difference = compareTutorialOutput(step.expected, printed.split(work).join('<work>'));
      expect(difference, `page line ${step.line}`).toBeUndefined();
    }
    for (const dir of ['unpacked', 'signed']) expect(existsSync(join(work, dir, 'manifest.json'))).toBe(true);
    expect(existsSync(join(work, 'signed', 'signature'))).toBe(true);
    expect(existsSync(join(work, 'unpacked', 'signature'))).toBe(false);
  });
});
