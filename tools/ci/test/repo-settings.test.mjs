// tools/ci/repo-settings.sh against a fake `gh` first on PATH (task FND-708). Nothing here reaches GitHub.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { fixture } from './repo-settings-fixture.mjs';

const CHANGING = /(^| )(-X|--method) (PATCH|PUT|POST|DELETE)\b|(^| )-[fF] /;

test('a dry run prints the calls, makes no gh call at all and changes nothing', () => {
  const f = fixture();
  try {
    for (const args of [['--dry-run', '--repo', 'o/r'], ['--repo', 'o/r']]) {
      const r = f.run(args);
      assert.equal(r.code, 0, r.err);
      assert.match(r.out, /gh api -X PATCH repos\/o\/r -F allow_squash_merge=true -F allow_merge_commit=false -F allow_rebase_merge=false -F delete_branch_on_merge=true/);
      assert.match(r.out, /gh api -X PUT repos\/o\/r\/actions\/permissions\/fork-pr-contributor-approval -f approval_policy=all_external_contributors/);
      assert.deepEqual(f.calls(), []);
    }
    assert.equal(f.state(), 'true true true false');
  } finally {
    f.cleanup();
  }
});

test('the repository comes from the git remote of the checkout when --repo is not given', () => {
  const f = fixture();
  try {
    const r = f.run(['--dry-run']);
    assert.equal(r.code, 0, r.err);
    assert.match(r.out, /gh api -X PATCH repos\/[^/ ]+\/[^/ ]+ /);
  } finally {
    f.cleanup();
  }
});

test('an unknown argument or a bad repository name exits 2 and calls nothing', () => {
  const f = fixture();
  try {
    assert.equal(f.run(['--force']).code, 2);
    assert.equal(f.run(['--apply', '--repo', 'nonsense']).code, 2);
    assert.deepEqual(f.calls(), []);
  } finally {
    f.cleanup();
  }
});

test('--apply without the typed repository name changes nothing: no changing call reaches gh', () => {
  const f = fixture();
  try {
    for (const input of ['', '\n', 'yes\n', 'o\n', 'O/R\n', 'o/r extra\n']) {
      const r = f.run(['--apply', '--repo', 'o/r'], { input });
      assert.equal(r.code, 2, `input ${JSON.stringify(input)}: ${r.err}`);
      assert.match(r.out, /target repository: o\/r/);
      assert.match(r.err, /not confirmed/);
    }
    assert.ok(f.calls().length > 0, 'the target is read');
    assert.deepEqual(f.calls().filter((c) => CHANGING.test(c)), []);
    assert.equal(f.state(), 'true true true false');
    assert.equal(f.policy(), 'first_time_contributors_new_to_github');
  } finally {
    f.cleanup();
  }
});

test('--apply with the typed name makes exactly the PATCH and the PUT, then reads back', () => {
  const f = fixture();
  try {
    const r = f.run(['--apply', '--repo', 'o/r'], { input: 'o/r\n' });
    assert.equal(r.code, 0, r.out + r.err);
    const changing = f.calls().filter((c) => CHANGING.test(c));
    assert.deepEqual(changing, [
      'api -X PATCH repos/o/r -F allow_squash_merge=true -F allow_merge_commit=false -F allow_rebase_merge=false -F delete_branch_on_merge=true',
      'api -X PUT repos/o/r/actions/permissions/fork-pr-contributor-approval -f approval_policy=all_external_contributors',
    ]);
    assert.equal(f.state(), 'true false false true');
    assert.equal(f.policy(), 'all_external_contributors');
    const calls = f.calls();
    assert.ok(calls.indexOf(changing[1]) < calls.length - 1, 'a read follows the last change');
    assert.match(r.out, /applied and read back/);
  } finally {
    f.cleanup();
  }
});

test('--apply fails when the read back differs from what was set', () => {
  const f = fixture();
  try {
    const r = f.run(['--apply', '--repo', 'o/r'], { input: 'o/r\n', env: { FAKE_GH_IGNORE_WRITES: '1' } });
    assert.equal(r.code, 1);
    assert.match(r.err, /read back 'true true true false'/);
    assert.match(r.err, /read back approval policy 'first_time_contributors_new_to_github'/);
  } finally {
    f.cleanup();
  }
});

test('the script only ever uses -X with a changing call, so gh never turns a read into a POST', () => {
  const f = fixture();
  try {
    f.run(['--apply', '--repo', 'o/r'], { input: 'o/r\n' });
    for (const call of f.calls().filter((c) => / -[fF] /.test(c))) assert.match(call, /^api -X (PATCH|PUT) /);
  } finally {
    f.cleanup();
  }
});
