// Proves tools/guardrails/test-removal.mjs (task 5.8) against fixture git repositories in temporary
// folders: each marker and each deletion is found with file, line and test name, and the false-positive cases
// (rename, move, reworded test, a marker in a string or a comment, a new @wip scenario) and a clean diff are not.
// Run: node --test tools/guardrails/test/test-removal.test.mjs
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { after, describe, it } from 'node:test';
import { detect, formatFinding, main } from '../test-removal.mjs';

const tmp = mkdtempSync(join(tmpdir(), 'test-removal-'));
after(() => rmSync(tmp, { recursive: true, force: true }));
let seq = 0;

const git = (cwd, ...args) =>
  execFileSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@example.com', '-c', 'commit.gpgsign=false', ...args], { cwd, stdio: 'pipe' });

/** A repo whose `main` holds `before`; its branch `change` holds `before` with `after` applied (null deletes). */
function repo(before, after_) {
  const dir = join(tmp, `r${seq++}`);
  mkdirSync(dir);
  git(dir, 'init', '-q', '-b', 'main');
  const write = (files) => {
    for (const [p, c] of Object.entries(files)) {
      mkdirSync(dirname(join(dir, p)), { recursive: true });
      writeFileSync(join(dir, p), c);
    }
  };
  write(before);
  git(dir, 'add', '-A');
  git(dir, 'commit', '-q', '-m', 'base');
  git(dir, 'checkout', '-q', '-b', 'change');
  if (typeof after_ === 'function') after_(dir);
  else {
    for (const [p, c] of Object.entries(after_)) {
      if (c === null) rmSync(join(dir, p));
      else write({ [p]: c });
    }
  }
  git(dir, 'add', '-A');
  git(dir, 'commit', '-q', '-m', 'change');
  return dir;
}
const lines = (dir) => detect({ root: dir }).map(formatFinding);

const dartTests = (extra = '') =>
  `import 'package:test/test.dart';\nvoid main() {\n  test('adds numbers', () {\n    expect(1 + 1, 2);\n  });\n  test('subtracts numbers', () {\n    expect(2 - 1, 1);\n  }${extra});\n}\n`;

describe('deleted tests', () => {
  it('reports a deleted test file with each of its tests', () => {
    const dir = repo({ 'packages/a/test/math_test.dart': dartTests() }, { 'packages/a/test/math_test.dart': null });
    assert.deepEqual(lines(dir), [
      'packages/a/test/math_test.dart:3: deleted test file: adds numbers',
      'packages/a/test/math_test.dart:6: deleted test file: subtracts numbers',
    ]);
  });

  it('reports a deleted test file that holds no extractable case as one line', () => {
    const dir = repo({ 'tools/x/test/run_test.sh': 'echo hi\n' }, { 'tools/x/test/run_test.sh': null });
    assert.deepEqual(lines(dir), ['tools/x/test/run_test.sh:1: deleted test file: (whole file)']);
  });

  it('reports a test case removed from a file', () => {
    const dir = repo({ 'a/test/m_test.dart': dartTests() }, { 'a/test/m_test.dart': dartTests().replace(/  test\('subtracts[^]*?\n  \}\);\n/, '') });
    assert.deepEqual(lines(dir), ['a/test/m_test.dart:6: removed test: subtracts numbers']);
  });

  it('does not report a rename of the file', () => {
    const dir = repo({ 'a/test/m_test.dart': dartTests() }, (d) => renameSync(join(d, 'a/test/m_test.dart'), join(d, 'a/test/math_test.dart')));
    assert.deepEqual(lines(dir), []);
  });

  it('does not report tests moved to another file', () => {
    const dir = repo(
      { 'a/test/m_test.dart': dartTests(), 'a/test/n_test.dart': dartTests().replace(/adds numbers|subtracts numbers/g, (s) => `n ${s}`) },
      { 'a/test/m_test.dart': null, 'a/test/n_test.dart': dartTests() + dartTests().replace(/adds numbers|subtracts numbers/g, (s) => `n ${s}`).replace(/^import.*\n/, '') },
    );
    assert.deepEqual(lines(dir), []);
  });

  it('does not report a reworded test (similar name, same file)', () => {
    const dir = repo({ 'a/test/m_test.dart': dartTests() }, { 'a/test/m_test.dart': dartTests().replace('subtracts numbers', 'subtracts two numbers') });
    assert.deepEqual(lines(dir), []);
  });

  it('does not report a reworded test whose body is unchanged', () => {
    const dir = repo({ 'a/test/m_test.dart': dartTests() }, { 'a/test/m_test.dart': dartTests().replace('adds numbers', 'sum of one and one') });
    assert.deepEqual(lines(dir), []);
  });

  it('reports a test replaced by an unrelated one', () => {
    const dir = repo({ 'a/test/m_test.dart': dartTests() }, { 'a/test/m_test.dart': dartTests().replace('subtracts numbers', 'parses dates').replace('expect(2 - 1, 1)', 'expect(DateTime(1), isNotNull)') });
    assert.deepEqual(lines(dir), ['a/test/m_test.dart:6: removed test: subtracts numbers']);
  });

  it('does not report a deleted non-test helper under test/', () => {
    const dir = repo({ 'a/test/support/helper.dart': 'int one() => 1;\n' }, { 'a/test/support/helper.dart': null });
    assert.deepEqual(lines(dir), []);
  });

  it('reports a deleted Gherkin scenario and a deleted feature file', () => {
    const feature = 'Feature: F\n\n  Scenario: One\n    Given a\n\n  Scenario: Two\n    Given b\n';
    assert.deepEqual(lines(repo({ 'features/x/f.feature': feature }, { 'features/x/f.feature': feature.replace(/\n  Scenario: Two\n    Given b\n/, '') })), ['features/x/f.feature:6: removed test: Two']);
    assert.deepEqual(lines(repo({ 'features/x/f.feature': feature }, { 'features/x/f.feature': null })), [
      'features/x/f.feature:3: deleted test file: One',
      'features/x/f.feature:6: deleted test file: Two',
    ]);
  });
});

describe('added skip markers', () => {
  const found = (before, after_, path, expected) => assert.deepEqual(lines(repo({ [path]: before }, { [path]: after_ })), expected);

  it('Dart skip:', () => found(dartTests(), dartTests(", skip: 'later'"), 'a/test/m_test.dart', ["a/test/m_test.dart:8: added skip marker skip:: subtracts numbers"]));
  it('Dart skip: false is not a marker', () => found(dartTests(), dartTests(', skip: false'), 'a/test/m_test.dart', []));
  it('Dart @Skip', () =>
    found(dartTests(), `@Skip('why')\n${dartTests()}`, 'a/test/m_test.dart', ['a/test/m_test.dart:1: added skip marker @Skip: adds numbers']));
  it('Dart markTestSkipped', () =>
    found(dartTests(), dartTests().replace('expect(1 + 1, 2);', 'markTestSkipped("no");'), 'a/test/m_test.dart', ['a/test/m_test.dart:4: added skip marker markTestSkipped: adds numbers']));

  const vitest = (m = '') => `import { it, describe } from 'vitest';\ndescribe${m && ''}('math', () => {\n  it${m}('adds', () => {});\n  it('subtracts', () => {});\n});\n`;
  for (const mod of ['skip', 'todo', 'only']) {
    it(`vitest it.${mod}`, () => found(vitest(), vitest(`.${mod}`), 'p/test/m.test.ts', [`p/test/m.test.ts:3: added skip marker .${mod}: adds`]));
  }
  it('vitest describe.skip', () =>
    found(vitest(), vitest().replace("describe('math'", "describe.skip('math'"), 'p/test/m.test.ts', ['p/test/m.test.ts:2: added skip marker .skip: math']));
  it('vitest xit', () => found(vitest(), vitest().replace("  it('adds'", "  xit('adds'"), 'p/test/m.test.ts', ['p/test/m.test.ts:3: added skip marker x-prefixed test: adds']));

  const nodeTest = (body = '') => `import test from 'node:test';\ntest('works', async (t) => {\n  ${body}\n});\ntest('also works', () => {});\n`;
  it('node:test t.skip', () => found(nodeTest(), nodeTest("t.skip('no');"), 'tools/x.test.mjs', ['tools/x.test.mjs:3: added skip marker t.skip: works']));
  it('node:test t.todo', () => found(nodeTest(), nodeTest("t.todo('later');"), 'tools/x.test.mjs', ['tools/x.test.mjs:3: added skip marker t.todo: works']));
  it('node:test { skip: true }', () =>
    found(nodeTest(), nodeTest().replace("test('also works', () => {}", "test('also works', { skip: true }, () => {}"), 'tools/x.test.mjs', ['tools/x.test.mjs:5: added skip marker skip:: also works']));
  it('node:test .only', () =>
    found(nodeTest(), nodeTest().replace("test('works'", "test.only('works'"), 'tools/x.test.mjs', ['tools/x.test.mjs:2: added skip marker .only: works']));

  const kotlin = (a = '') => `class MathTest {\n  ${a}@Test\n  fun adds() {}\n  @Test\n  fun \`subtracts two\`() {}\n}\n`;
  it('Kotlin @Ignore', () => found(kotlin(), kotlin('@Ignore("x") '), 'app/src/test/MathTest.kt', ['app/src/test/MathTest.kt:2: added skip marker @Ignore: adds']));
  it('Kotlin @Disabled', () =>
    found(kotlin(), kotlin().replace('  @Test\n  fun `subtracts', '  @Disabled @Test\n  fun `subtracts'), 'app/src/test/MathTest.kt', ['app/src/test/MathTest.kt:4: added skip marker @Disabled: subtracts two']));

  const swift = (b = '') => `final class MathTests: XCTestCase {\n  func testAdds() throws {\n    ${b}\n  }\n  func testSubtracts() {}\n}\n`;
  it('Swift XCTSkip', () => found(swift(), swift('throw XCTSkip("no")'), 'ios/RunnerTests/MathTests.swift', ['ios/RunnerTests/MathTests.swift:3: added skip marker XCTSkip: testAdds']));
  it('Swift XCTSkipIf', () => found(swift(), swift('try XCTSkipIf(true)'), 'ios/RunnerTests/MathTests.swift', ['ios/RunnerTests/MathTests.swift:3: added skip marker XCTSkip: testAdds']));

  const feature = (tag = '') => `Feature: F\n\n  ${tag}\n  Scenario: One\n    Given a\n\n  Scenario: Two\n    Given b\n`;
  it('Gherkin @wip added to a scenario that had none', () => found(feature(), feature('@wip @FND-1'), 'features/x/f.feature', ['features/x/f.feature:4: added @wip: One']));
  it('Gherkin @owner-run added to a scenario that had none', () => found(feature(), feature('@owner-run'), 'features/x/f.feature', ['features/x/f.feature:4: added @owner-run: One']));
  it('Gherkin @wip on the feature reports every scenario', () =>
    found(feature(), feature().replace('Feature: F', '@wip @FND-1\nFeature: F'), 'features/x/f.feature', ['features/x/f.feature:5: added @wip: One', 'features/x/f.feature:8: added @wip: Two']));
});

describe('false positives', () => {
  it('a marker in a string or a comment is not a marker', () => {
    const noisy = `import 'package:test/test.dart';\nvoid main() {\n  test('adds', () {\n    // skip: true  markTestSkipped('x')\n    final s = "test('a', () {}, skip: true) @Skip";\n    final t = '''\n    skip: 'multi line' it.skip(\n    ''';\n    /* it.skip('x') */\n  });\n}\n`;
    const dir = repo({ 'a/test/m_test.dart': dartTests().replace(/subtracts/g, 'adds') }, { 'a/test/m_test.dart': noisy });
    assert.deepEqual(lines(dir).filter((l) => l.includes('skip marker')), []);
    const js = repo({ 'p/test/m.test.js': "it('a', () => {});\n" }, { 'p/test/m.test.js': "it('a', () => {\n  const s = 'it.skip(x) t.skip()';\n  // describe.only('x')\n  const r = `skip: true ${1}`;\n});\n" });
    assert.deepEqual(lines(js), []);
    const kt = repo({ 'app/src/test/AT.kt': '@Test\nfun a() {}\n' }, { 'app/src/test/AT.kt': '@Test\nfun a() {\n  val s = "@Ignore @Disabled"\n  // @Ignore\n}\n' });
    assert.deepEqual(lines(kt), []);
    const sw = repo({ 'x/ATests.swift': 'func testA() {}\n' }, { 'x/ATests.swift': 'func testA() {\n  let s = "XCTSkip"\n  // XCTSkip\n}\n' });
    assert.deepEqual(lines(sw), []);
  });

  it('a test that already carried a marker keeps it when the file moves or the test is reworded', () => {
    const before = dartTests(", skip: 'owner'");
    const moved = repo({ 'a/test/m_test.dart': before }, (d) => renameSync(join(d, 'a/test/m_test.dart'), join(d, 'a/test/moved_test.dart')));
    assert.deepEqual(lines(moved), []);
    const reworded = repo({ 'a/test/m_test.dart': before }, { 'a/test/m_test.dart': before.replace('subtracts numbers', 'subtracts two numbers') });
    assert.deepEqual(lines(reworded), []);
  });

  it('a NEW Gherkin scenario may carry @wip @TASK, and removing @wip is fine', () => {
    const base = 'Feature: F\n\n  @wip @FND-1\n  Scenario: One\n    Given a\n';
    const dir = repo({ 'features/x/f.feature': base }, { 'features/x/f.feature': `${base}\n  @wip @FND-2\n  Scenario: Two\n    Given b\n`.replace('  @wip @FND-1\n', '') });
    assert.deepEqual(lines(dir), []);
  });

  it('an existing @wip scenario stays quiet', () => {
    const base = 'Feature: F\n\n  @wip @FND-1\n  Scenario: One\n    Given a\n';
    assert.deepEqual(lines(repo({ 'features/x/f.feature': base }, { 'features/x/f.feature': base.replace('Given a', 'Given the a') })), []);
  });

  it('an added test, an edited test and a non-test change are clean', () => {
    const dir = repo(
      { 'a/test/m_test.dart': dartTests(), 'a/lib/x.dart': 'int x = 1;\n' },
      { 'a/test/m_test.dart': dartTests().replace('expect(1 + 1, 2)', 'expect(2, 2)').replace(/\}\);\n$/, "  test('new one', () {});\n});\n"), 'a/lib/x.dart': 'int x = 2;\n' },
    );
    assert.deepEqual(lines(dir), []);
  });
});

describe('command line', () => {
  const run = (dir, ...args) => {
    let out = '';
    let err = '';
    const code = main(['--root', dir, ...args], { out: (s) => (out += s), err: (s) => (err += s) });
    return { code, out, err };
  };

  it('a clean diff exits 0 and says so', () => {
    const r = run(repo({ 'a/test/m_test.dart': dartTests() }, { 'a/lib/y.dart': 'int y = 1;\n' }));
    assert.equal(r.code, 0);
    assert.match(r.out, /no deleted tests and no added skip markers/);
  });

  it('findings exit 1 with one line each and a count', () => {
    const r = run(repo({ 'a/test/m_test.dart': dartTests() }, { 'a/test/m_test.dart': null }));
    assert.equal(r.code, 1);
    assert.deepEqual(r.out.trim().split('\n'), [
      'a/test/m_test.dart:3: deleted test file: adds numbers',
      'a/test/m_test.dart:6: deleted test file: subtracts numbers',
      'test-removal: 2 finding(s)',
    ]);
  });

  it('--base and --head select the range and a bad ref exits 2', () => {
    const dir = repo({ 'a/test/m_test.dart': dartTests() }, { 'a/test/m_test.dart': null });
    assert.equal(run(dir, '--base', 'change', '--head', 'change').code, 0);
    assert.equal(run(dir, '--base', 'nope').code, 2);
    assert.equal(run(dir, '--bogus', 'x').code, 2);
  });
});
