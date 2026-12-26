// `make push-report` against fixture repositories (bootstrap-foundation 7.7): the scenarios "Agent lowers a threshold",
// "Skipped or deleted tests" and "Commit subject not conventional" and the cases around them. Git only; no network.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { after, describe, it } from 'node:test';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { ANALYSIS, createFixture } from './fixture.mjs';
import { isConventional, main } from '../run.mjs';

const fixtures = [];
const fixture = (extra) => {
  const f = createFixture(extra);
  fixtures.push(f);
  return f;
};
after(() => fixtures.forEach((f) => f.cleanup()));

describe('nothing to report', () => {
  it('ordinary commits: the first line says so and the exit code is 0', () => {
    const f = fixture();
    f.write('app/lib/main.dart', 'void main() { print(1); }\n');
    f.commit('feat(app): print one (FND-1)');
    f.write('app/lib/other.dart', '// x\n');
    f.commit('fix: another');
    const r = f.report();
    assert.equal(r.code, 0, r.out);
    assert.equal(r.out, 'Push report: 2 commits (main..HEAD). Nothing to look at.\n');
  });

  it('no commits at all is a report, not an error', () => {
    const f = fixture();
    const r = f.report();
    assert.equal(r.code, 0);
    assert.match(r.out, /^Push report: 0 commits \(main\.\.HEAD\)\. Nothing to look at\.\n$/);
  });
});

describe('guardrail files', () => {
  it('Agent lowers a threshold: names the file, says what it protects, marks it weakened and exits 0', () => {
    const f = fixture();
    f.write('tools/coverage/thresholds.json', '{\n  "golpo_core": 80,\n  "app": 70\n}\n');
    f.commit('chore: relax coverage');
    const r = f.report();
    assert.equal(r.code, 0, r.out);
    const [first, ...rest] = r.out.split('\n');
    assert.equal(first, 'Push report: 1 commit (main..HEAD). Look at: 1 weakened guardrail.');
    assert.match(r.out, /WEAKENED\s+tools\/coverage\/thresholds\.json: the lowest coverage each package may have \(\+1 -1 lines\)/);
    assert.match(r.out, /threshold golpo_core lowered from 85 to 80/);
    assert.ok(rest.length > 0);
  });

  it('a raised threshold or a new package is an ordinary change', () => {
    const f = fixture();
    f.write('tools/coverage/thresholds.json', '{\n  "golpo_core": 90,\n  "app": 70,\n  "new": 10\n}\n');
    f.commit('chore: raise coverage');
    const r = f.report();
    assert.equal(r.code, 0);
    assert.match(r.out, /Look at: 1 other guardrail file\./);
    assert.match(r.out, /changed\s+tools\/coverage\/thresholds\.json/);
    assert.doesNotMatch(r.out, /WEAKENED/);
  });

  it('a removed threshold is weakened', () => {
    const f = fixture();
    f.write('tools/coverage/thresholds.json', '{\n  "golpo_core": 85\n}\n');
    f.commit('chore: drop app threshold');
    assert.match(f.report().out, /threshold app removed \(was 70\)/);
  });

  it('analysis options: a rule removed, an error lowered, an exclude added and a strict flag off stand out', () => {
    const f = fixture();
    f.write(
      'analysis_options.yaml',
      ANALYSIS.replace('    - avoid_print\n', '').replace('unused_import: error', 'unused_import: ignore').replace('strict-casts: true', 'strict-casts: false').replace('    - "**/build/**"\n', '    - "**/build/**"\n    - "app/lib/**"\n'),
    );
    f.commit('chore: lints');
    const r = f.report();
    assert.equal(r.code, 0);
    for (const w of ['lint rule avoid_print removed', 'analyzer rule unused_import lowered from error to ignore', 'strict-casts turned off', 'new exclude app/lib/**']) {
      assert.ok(r.out.includes(w), `${w}\n${r.out}`);
    }
  });

  it('analysis options: a rule added or a comment edit is not weakened', () => {
    const f = fixture();
    f.write('analysis_options.yaml', `# comment\n${ANALYSIS.replace('    - avoid_print\n', '    - avoid_print\n    - unawaited_futures\n')}`);
    f.commit('chore: lints');
    const r = f.report();
    assert.doesNotMatch(r.out, /WEAKENED/);
    assert.match(r.out, /changed\s+analysis_options\.yaml: the analyzer and lint rules \(\+2 -0 lines\)/);
  });

  it('licence list: a new entry is weakened; a changed reason is not guessed at', () => {
    const f = fixture();
    f.write('tools/audit/allowed-licences.txt', '# list\nallow MIT | because\nallow GPL-3.0-only | nobody asked\n');
    f.commit('chore: licences');
    const r = f.report();
    assert.match(r.out, /new entry: allow GPL-3\.0-only/);
    assert.doesNotMatch(r.out, /new entry: allow MIT/);
  });

  it('trace list: a removed capability is weakened, an added one is not', () => {
    const f = fixture();
    f.write('tools/trace/in-progress.txt', '# list\nchange:one\nchange:three\n');
    f.commit('chore: trace');
    const r = f.report();
    assert.match(r.out, /no longer enforced: change:two/);
    assert.doesNotMatch(r.out, /change:three/);
  });

  it('a file that cannot be judged is only listed with its size, never marked weakened', () => {
    const f = fixture();
    f.write('tools/trace/trace.mjs', '// trace\n// more\n// more\n');
    f.write('.github/workflows/ci.yml', 'name: CI\n');
    f.commit('ci: add a workflow');
    const r = f.report();
    assert.match(r.out, /Look at: 2 other guardrail files\./);
    assert.match(r.out, /changed\s+tools\/trace\/trace\.mjs: the check that every scenario has a test \(\+2 -0 lines\)/);
    assert.match(r.out, /changed\s+\.github\/workflows\/ci\.yml: what runs on GitHub \(new file\)/);
    assert.doesNotMatch(r.out, /WEAKENED/);
  });

  it('a deleted guardrail file stands out', () => {
    const f = fixture();
    f.remove('tools/trace/trace.mjs');
    f.commit('chore: remove the trace check');
    const r = f.report();
    assert.equal(r.code, 0);
    assert.match(r.out, /REMOVED\s+tools\/trace\/trace\.mjs: .*DELETED/);
  });

  it('a moved guardrail file is found by its old and its new path', () => {
    const f = fixture();
    f.move('tools/trace/trace.mjs', 'tools/trace/check.mjs');
    f.commit('refactor: rename the trace check');
    const r = f.report();
    assert.match(r.out, /tools\/trace\/check\.mjs: .*moved from tools\/trace\/trace\.mjs/);
  });

  it('removing a path from CODEOWNERS does not hide a change to it in the same push', () => {
    const f = fixture();
    f.write('CODEOWNERS', '# nothing\n');
    f.write('tools/trace/trace.mjs', '// gone soft\n');
    f.commit('chore: forget the guard');
    const r = f.report();
    assert.match(r.out, /tools\/trace\/trace\.mjs/);
  });

  it('a path marked [not yet] does not matter until its file appears', () => {
    const f = fixture();
    f.write('lefthook.yml', 'pre-commit: {}\n');
    f.commit('chore: add the hook');
    assert.match(f.report().out, /new file/);
  });
});

describe('tests removed or skipped', () => {
  it('Skipped or deleted tests: listed, exit code 0', () => {
    const f = fixture();
    f.write('app/test/main_test.dart', "void main() {\n  test('starts', () {});\n  test('stops', () {}, skip: 'later');\n}\n");
    f.commit('test: skip one');
    const r = f.report();
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /Look at: 1 removed or skipped test\./);
    assert.match(r.out, /app\/test\/main_test\.dart:3: added skip marker skip[:]: stops/);
  });

  it('a deleted test file is listed by name', () => {
    const f = fixture();
    f.remove('app/test/main_test.dart');
    f.commit('test: drop them');
    const r = f.report();
    assert.equal(r.code, 0);
    assert.match(r.out, /app\/test\/main_test\.dart:\d+: deleted test file: starts/);
    assert.match(r.out, /Tests removed or skipped \(shown, they do not hold up the push\)/);
  });

  it('a renamed or moved test file is not a removal', () => {
    const f = fixture();
    f.move('app/test/main_test.dart', 'app/test/player/main_test.dart');
    f.commit('test: move the tests');
    const r = f.report();
    assert.equal(r.code, 0);
    assert.equal(r.out, 'Push report: 1 commit (main..HEAD). Nothing to look at.\n');
  });
});

describe('commit subjects', () => {
  it('Commit subject not conventional: fails with an example of a valid subject', () => {
    const f = fixture();
    f.commit('fixed stuff');
    const sha = f.git('rev-parse', '--short=8', 'HEAD');
    const r = f.report();
    assert.equal(r.code, 1);
    assert.match(r.out.split('\n')[0], /1 commit subject must be fixed first\.$/);
    assert.ok(r.out.includes(`${sha} fixed stuff`), r.out);
    assert.match(r.out, /A valid subject looks like: feat\(player\): add the sleep timer \(PLY-123\)/);
  });

  it('a guardrail change and a bad subject together exit 1 only because of the subject', () => {
    const f = fixture();
    f.write('tools/coverage/thresholds.json', '{"golpo_core": 1, "app": 1}\n');
    f.commit('chore: lower');
    assert.equal(f.report().code, 0);
    f.commit('wip');
    assert.equal(f.report().code, 1);
  });

  it('the subjects this repository really uses pass', () => {
    for (const s of ['feat(library): add shelves (LIB-12)', 'fix: a crash', 'docs(openspec): tick 7.26; the device journeys are built; board mirrors the re-plan', 'chore(board): claims', 'test(library): regenerate the 200% goldens (LIB-321)', 'feat!: drop the old format', 'refactor(core)!: rename', 'Revert "feat: x"', 'ci: run on main', 'build: pin node', 'style: format', 'perf(player): faster seek']) {
      assert.ok(isConventional(s), s);
    }
    for (const s of ['fixed stuff', 'Fix the thing', 'feat:no space', 'feat(): empty scope', 'updates: x', 'feat(a) b', 'WIP', '']) assert.ok(!isConventional(s), s);
  });

  it('merge commits are not judged by their subject', () => {
    const f = fixture();
    f.git('checkout', '-q', '-b', 'side');
    f.write('app/lib/side.dart', '// side\n');
    f.commit('feat: side work');
    f.git('checkout', '-q', 'change');
    f.write('app/lib/main.dart', 'void main() { print(2); }\n');
    f.commit('fix: main work');
    f.git('merge', '-q', '--no-ff', '-m', 'Merge branch side into change', 'side');
    const r = f.report();
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /^Push report: 3 commits/);
  });

  it('a commit made on top of main whose subject is bad inside a merged branch still counts', () => {
    const f = fixture();
    f.git('checkout', '-q', '-b', 'side');
    f.commit('bad subject');
    f.git('checkout', '-q', 'change');
    f.commit('fix: main work');
    f.git('merge', '-q', '--no-ff', '-m', 'Merge side', 'side');
    assert.equal(f.report().code, 1);
  });
});

describe('the base and the head', () => {
  it('an unknown base is an error, never an empty report', () => {
    const f = fixture();
    const r = f.report({ base: 'origin/main' });
    assert.equal(r.code, 1);
    assert.match(r.out, /^Push report: NOT MADE\. The base "origin\/main" is not known in this repository/);
  });

  it('an unknown head is an error', () => {
    const f = fixture();
    const r = f.report({ head: 'nope' });
    assert.equal(r.code, 1);
    assert.match(r.out, /NOT MADE\. The commit to push "nope" is not known/);
  });

  it('a repository without CODEOWNERS cannot be reported', () => {
    const f = fixture({ CODEOWNERS: null });
    f.commit('chore: x');
    const r = f.report();
    assert.equal(r.code, 1);
    assert.match(r.out, /NOT MADE\. There is no CODEOWNERS file/);
  });

  it('HEAD names an exact commit that is not the checked-out one', () => {
    const f = fixture();
    f.write('tools/coverage/thresholds.json', '{"golpo_core": 1, "app": 1}\n');
    const first = f.commit('chore: lower');
    f.commit('oops');
    const r = f.report({ head: first });
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /^Push report: 1 commit \(main\.\.[0-9a-f]{40}\)\. Look at: 1 weakened guardrail\./);
  });

  it('a base that is ahead says so, with nothing to push', () => {
    const f = fixture();
    f.write('app/lib/main.dart', '// a\n');
    f.commit('feat: a');
    f.git('checkout', '-q', 'main');
    f.write('app/lib/other.dart', '// b\n');
    f.commit('feat: b');
    f.write('app/lib/third.dart', '// c\n');
    f.commit('feat: c');
    f.git('checkout', '-q', 'change');
    const r = f.report();
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /^Push report: 1 commit \(main\.\.HEAD\)\. Nothing to look at\./);
    assert.match(r.out, /Note: main is 2 commits ahead of HEAD/);
    // and a branch with no commits of its own, behind the base
    f.git('checkout', '-q', '-b', 'old', 'main~2');
    assert.match(f.report().out, /^Push report: 0 commits.*\nNote: main is 2 commits ahead/);
  });

  it('reads git only: it makes no commit, no ref and no network call', () => {
    const f = fixture();
    f.commit('feat: a');
    const before = f.git('for-each-ref') + f.git('rev-parse', 'HEAD');
    f.report();
    assert.equal(f.git('for-each-ref') + f.git('rev-parse', 'HEAD'), before);
    assert.equal(f.git('status', '--porcelain'), '');
  });
});

describe('the command', () => {
  const here = dirname(fileURLToPath(import.meta.url));
  it('reads BASE and HEAD from the environment and prints the report', () => {
    const f = fixture();
    f.commit('feat: a');
    const sha = f.commit('feat: b');
    f.commit('feat: c');
    const r = spawnSync(process.execPath, [join(here, '../run.mjs')], { encoding: 'utf8', env: { ...process.env, PUSH_REPORT_ROOT: f.root, BASE: 'main', HEAD: sha } });
    assert.equal(r.status, 0, r.stderr);
    assert.match(r.stdout, /^Push report: 2 commits \(main\.\./);
  });

  it('main() returns the exit code and rejects an unknown option', () => {
    let text = '';
    assert.equal(main(['--wat', 'x'], {}, { out: (s) => (text += s) }), 1);
    assert.match(text, /usage:/);
  });
});
