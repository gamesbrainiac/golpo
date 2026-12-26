import { copyFileSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { Then, When } from '@cucumber/cucumber';

// Steps of the "Pre-commit gate" scenarios (tasks FND-502, FND-503, FND-504): the real hook (lefthook +
// tools/hooks/secret-scan.sh + gitleaks) installed by the real tools/hooks/install.sh into a throwaway
// repository, with git isolated from the machine's configuration (GIT_CONFIG_GLOBAL and
// GIT_CONFIG_SYSTEM point at nothing). Needs lefthook and gitleaks on PATH, as `make setup` does.
// The invented secret is assembled here at run time so no scanner flags this file.

const root = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const isolated = {
  GIT_CONFIG_GLOBAL: '/dev/null',
  GIT_CONFIG_SYSTEM: '/dev/null',
  GIT_AUTHOR_NAME: 't',
  GIT_AUTHOR_EMAIL: 't@example.com',
  GIT_COMMITTER_NAME: 't',
  GIT_COMMITTER_EMAIL: 't@example.com',
};
const secret = ['xK9fQ2mZ7pL4', 'vB8nR3tY6wH1cD5sA0jE'].join('');

function repoWithHook(world) {
  world.createFixtureRepo();
  mkdirSync(join(world.repoDir, 'tools/hooks'), { recursive: true });
  copyFileSync(join(root, 'tools/hooks/install.sh'), join(world.repoDir, 'tools/hooks/install.sh'));
  copyFileSync(join(root, 'tools/hooks/secret-scan.sh'), join(world.repoDir, 'tools/hooks/secret-scan.sh'));
  copyFileSync(join(root, 'tools/hooks/keystore-scan.mjs'), join(world.repoDir, 'tools/hooks/keystore-scan.mjs'));
  for (const f of ['tools/versions.env', 'lefthook.yml', '.gitleaks.toml']) {
    copyFileSync(join(root, f), join(world.repoDir, f));
  }
  world.run('git', ['checkout', '-q', '-b', 'main'], { env: isolated });
  world.writeFile('README.md', 'base\n');
  world.run('git', ['add', '-A'], { env: isolated });
  world.run('git', ['-c', 'core.hooksPath=/dev/null', 'commit', '-q', '-m', 'base'], { env: isolated });
  world.run('bash', ['tools/hooks/install.sh'], { env: isolated });
  world.assertExitCode(0);
}

function commit(world, message) {
  world.run('git', ['add', '-A'], { env: isolated });
  world.run('git', ['commit', '-q', '-m', message], { env: isolated });
}

When('a contributor commits a Dart file that is not formatted', function () {
  repoWithHook(this);
  this.writeFile('lib/bad.dart', 'void main(){print(  "x" );}\n');
  commit(this, 'feat: add bad');
});

Then('the commit is accepted and nothing but the secret scan ran', function () {
  this.assertExitCode(0);
  assert.equal(this.result.stdout + this.result.stderr, '', 'a commit that passes prints nothing');
  const hooks = this.run('lefthook', ['dump'], { env: isolated });
  assert.equal(hooks.code, 0, hooks.stderr);
  const commands = [...hooks.stdout.matchAll(/^\s+run: (.*)$/gm)].map((m) => m[1].trim());
  assert.deepEqual(commands, ['bash tools/hooks/secret-scan.sh'], `lefthook.yml runs only the scan:\n${hooks.stdout}`);
  assert.doesNotMatch(hooks.stdout, /commit-msg|pre-push/, 'only the pre-commit hook is configured');
  const log = this.run('git', ['log', '--oneline'], { env: isolated });
  assert.match(log.stdout, /feat: add bad|fixed stuff/, 'the commit was made');
});

When('staged content contains a string matching an API key pattern', function () {
  repoWithHook(this);
  this.writeFile('src/config.txt', `one\ntwo\napi_key = "${secret}"\n`);
  commit(this, 'feat: add config');
});

Then('the commit is rejected and the file and line are reported without printing the secret', function () {
  this.assertExitCode(1);
  this.assertOutputContains('src/config.txt:3');
  this.assertOutputContains('gitleaks:allow');
  this.assertOutputContains('--no-verify');
  this.assertOutputLacks(secret);
  this.assertOutputLacks(secret.slice(0, 12));
  const count = this.run('git', ['rev-list', '--count', 'HEAD'], { env: isolated });
  assert.equal(count.stdout.trim(), '1', 'no commit was made');
});

When('the commit message is "fixed stuff"', function () {
  repoWithHook(this);
  this.writeFile('notes.md', 'some change\n');
  commit(this, 'fixed stuff');
});

Then('the commit is accepted, since the subject is checked only by the push report', function () {
  this.assertExitCode(0);
  assert.equal(this.result.stdout + this.result.stderr, '', 'a commit that passes prints nothing');
  const log = this.run('git', ['log', '--format=%s', '-1'], { env: isolated });
  assert.equal(log.stdout.trim(), 'fixed stuff');
});
