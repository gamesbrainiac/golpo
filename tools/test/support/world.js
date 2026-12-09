import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import assert from 'node:assert/strict';
import { After, setWorldConstructor } from '@cucumber/cucumber';

/** Scenario world: a throwaway git repository plus helpers to drive commands in it. */
export class GolpoWorld {
  repoDir = null;
  result = null;

  /** Create a temporary fixture repository (git init). Removed after the scenario. */
  createFixtureRepo() {
    this.repoDir = mkdtempSync(join(tmpdir(), 'golpo-fixture-'));
    this.run('git', ['init', '--quiet']);
    return this.repoDir;
  }

  /** Write a file (relative path, parent dirs created) into the fixture repo. */
  writeFile(relPath, content) {
    const full = join(this.repoDir, relPath);
    mkdirSync(dirname(full), { recursive: true });
    writeFileSync(full, content);
    return full;
  }

  /** Write a spec: openspec/specs/<cap>/spec.md, or the change delta when `change` is given. */
  writeSpec(capability, content, { change } = {}) {
    const base = change ? `openspec/changes/${change}/specs` : 'openspec/specs';
    return this.writeFile(`${base}/${capability}/spec.md`, content);
  }

  /** Write features/<capability>/<name>.feature. */
  writeFeature(capability, name, content) {
    return this.writeFile(`features/${capability}/${name}.feature`, content);
  }

  /** Write tools/trace/in-progress.txt from an array of `<change>:<capability>` lines. */
  writeInProgress(lines) {
    return this.writeFile('tools/trace/in-progress.txt', lines.join('\n') + '\n');
  }

  /** Run a command in the fixture repo; stores and returns { code, stdout, stderr }. */
  run(command, args = [], { env = {} } = {}) {
    const r = spawnSync(command, args, {
      cwd: this.repoDir,
      encoding: 'utf8',
      env: { ...process.env, ...env },
    });
    this.result = { code: r.status ?? -1, stdout: r.stdout ?? '', stderr: r.stderr ?? '' };
    return this.result;
  }

  /** Assert the last command's exit code equals `expected`. */
  assertExitCode(expected) {
    assert.equal(this.result.code, expected, this.#describe());
  }

  /** Assert the last command exited non-zero. */
  assertFailed() {
    assert.notEqual(this.result.code, 0, this.#describe());
  }

  /** Assert stdout+stderr contain `text`. */
  assertOutputContains(text) {
    const out = this.result.stdout + this.result.stderr;
    assert.ok(out.includes(text), `expected output to contain ${JSON.stringify(text)}\n${this.#describe()}`);
  }

  /** Assert stdout+stderr do not contain `text`. */
  assertOutputLacks(text) {
    const out = this.result.stdout + this.result.stderr;
    assert.ok(!out.includes(text), `expected output not to contain ${JSON.stringify(text)}\n${this.#describe()}`);
  }

  cleanup() {
    if (this.repoDir) rmSync(this.repoDir, { recursive: true, force: true });
    this.repoDir = null;
  }

  #describe() {
    const r = this.result;
    return `exit ${r?.code}\n--- stdout ---\n${r?.stdout}\n--- stderr ---\n${r?.stderr}`;
  }
}

setWorldConstructor(GolpoWorld);
After(function () {
  this.cleanup();
});
