import { When, Then } from '@cucumber/cucumber';
import { spawnSync } from 'node:child_process';
import { cpSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import assert from 'node:assert/strict';
import { ad, cli, expectFailure, expectOk, runScript, sdkDir, text } from '../support/author-docs.js';
import { OFFLINE_ENV } from '../support/sdk.js';

// Steps of the agent skill scenarios (features/plugin-author-docs/agent-skill.feature, REF-730). The skill's one
// source is packages/plugin_sdk/skills/golpo-plugin/SKILL.md; the real scripts run on scratch copies.

const SOURCE = join(sdkDir, 'skills', 'golpo-plugin', 'SKILL.md');
const scratch = (world) => {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-skill-bdd-'));
  ad(world).scratch.push(dir);
  return dir;
};

When(/^the SDK package contents are listed and a new plugin project is created$/, function () {
  const s = ad(this);
  const packed = spawnSync('npm', ['pack', '--dry-run', '--json', '--ignore-scripts'], { cwd: sdkDir, encoding: 'utf8', env: { ...process.env, ...OFFLINE_ENV }, maxBuffer: 64 * 1024 * 1024 });
  assert.equal(packed.status, 0, `npm pack --dry-run failed:\n${packed.stdout}${packed.stderr}`);
  s.files = JSON.parse(packed.stdout)[0].files.map((f) => f.path);
  s.project = join(scratch(this), 'org.example.skillcheck');
  expectOk({ ...cli(['init', s.project]), script: 'golpo-plugin init' });
});

Then(/^the package lists the skill and the project holds an identical copy of it for each agent tool$/, function () {
  const s = ad(this);
  assert.ok(s.files.includes('skills/golpo-plugin/SKILL.md'), `the package files do not list skills/golpo-plugin/SKILL.md: ${s.files.join(', ')}`);
  const source = readFileSync(SOURCE, 'utf8');
  for (const tool of ['.claude', '.agents']) {
    assert.equal(readFileSync(join(s.project, tool, 'skills', 'golpo-plugin', 'SKILL.md'), 'utf8'), source, `${tool}/skills/golpo-plugin/SKILL.md differs from the source`);
  }
});

When(/^a repository copy of the skill is edited and the mirror check runs$/, function () {
  const s = ad(this);
  const repo = scratch(this);
  for (const tool of ['.claude', '.agents']) cpSync(join(sdkDir, '..', '..', tool, 'skills', 'golpo-plugin'), join(repo, tool, 'skills', 'golpo-plugin'), { recursive: true });
  s.edited = join(repo, '.agents', 'skills', 'golpo-plugin', 'SKILL.md');
  writeFileSync(s.edited, `${readFileSync(s.edited, 'utf8')}\nan edit made by hand\n`);
  const r = spawnSync(process.execPath, [join(sdkDir, 'scripts', 'sync-skill.mjs'), '--check', '--repo', repo], { encoding: 'utf8' });
  s.last = { code: r.status ?? -1, stdout: r.stdout ?? '', stderr: r.stderr ?? '', script: 'sync-skill --check' };
});

Then(/^the check fails naming the copy and the command that regenerates it$/, function () {
  const s = ad(this);
  expectFailure(s.last, 'the mirror check');
  assert.ok(text(s.last).includes(s.edited), `the output does not name ${s.edited}:\n${text(s.last)}`);
  assert.match(text(s.last), /sync:skill/, `the output does not name the regenerating command:\n${text(s.last)}`);
});

When(/^CI executes the commands of the skill in a freshly created project with no network$/, function () {
  runScript(this, 'test:skill', [], { env: OFFLINE_ENV, task: 'REF-730' });
});

Then(/^each skill command succeeds$/, function () {
  const r = ad(this).last;
  expectOk(r, 'the skill command run');
  assert.match(text(r), /skill passed: \d+ commands/, text(r));
});

When(/^a command in the skill names a command that the CLI does not have$/, function () {
  const s = ad(this);
  const dir = scratch(this);
  const file = join(dir, 'SKILL.md');
  const source = readFileSync(SOURCE, 'utf8');
  const stale = source.replace('golpo-plugin build\n', 'golpo-plugin bild\n');
  assert.notEqual(stale, source, 'the skill has no `golpo-plugin build` line to make stale');
  mkdirSync(dir, { recursive: true });
  writeFileSync(file, stale);
  s.file = file;
  runScript(this, 'test:skill', ['--file', file], { env: OFFLINE_ENV, task: 'REF-730' });
});

Then(/^the skill check fails naming the file and the line$/, function () {
  const s = ad(this);
  expectFailure(s.last, 'the skill check');
  assert.match(text(s.last), new RegExp(`${s.file.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}:\\d+`), `the output does not name the file and line:\n${text(s.last)}`);
});
