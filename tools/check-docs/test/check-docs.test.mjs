import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { brokenLinks, classify, plan, relativeLinks } from '../check-docs.mjs';

const TOOL = fileURLToPath(new URL('../check-docs.mjs', import.meta.url));

function repo(t) {
  const root = mkdtempSync(join(tmpdir(), 'check-docs-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const put = (p, s) => { mkdirSync(dirname(join(root, p)), { recursive: true }); writeFileSync(join(root, p), s); };
  const env = Object.fromEntries(Object.entries(process.env).filter(([k]) => !k.startsWith('GIT_')));
  const git = (...a) => execFileSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@example.invalid', '-c', 'commit.gpgsign=false', ...a], { cwd: root, env });
  put('docs/a.md', 'a\n');
  put('lib/code.dart', 'x\n');
  git('init', '-q', '-b', 'main');
  git('add', '.');
  git('commit', '-qm', 'base');
  git('checkout', '-qb', 'work');
  const run = () => spawnSync('node', [TOOL, '--plan'], { cwd: root, env, encoding: 'utf8' });
  return { root, put, git, run };
}

test('only README.md and Markdown under docs/ are documents', () => {
  const { documents, others } = classify([
    'README.md', 'docs/a.md', 'docs/plugins/guides/b.md', 'docs/plugins/examples/search/src/index.ts',
    'openspec/config.yaml', 'openspec/changes/x/design.md', 'packages/golpo_plugin_host/doc/c.md',
    'features/x.feature', 'plugins/p/README.md', 'golpo.board.md', 'docs/first-device-test.md',
  ]);
  assert.deepEqual(documents, ['README.md', 'docs/a.md', 'docs/plugins/guides/b.md']);
  assert.equal(others.length, 6);
});

test('links: code is skipped, web and in-page links are ignored, a missing file is reported', (t) => {
  const { root, put } = repo(t);
  put('docs/b.md', '[a](a.md#top) [w](https://example.com) [t](#x) `[c](no.md)`\n```sh\n[d](no.md)\n```\n[gone](../lib/no.dart)\n[ref]: missing.md\n');
  assert.deepEqual(relativeLinks('[x](<y.md> "title")'), ['y.md']);
  assert.deepEqual(brokenLinks(root, ['docs/b.md']), ['docs/b.md: ../lib/no.dart', 'docs/b.md: missing.md']);
});

test('the plugin and safe-mode checks run only for their documents', () => {
  const names = (docs) => plan(docs).map(([n]) => n);
  assert.ok(!names(['docs/a.md']).some((n) => /SDK|plugin|safe-mode/.test(n)));
  assert.ok(names(['docs/plugins/README.md']).includes('SDK tests'));
  assert.ok(names(['docs/store-safe-mode.md']).includes('store safe-mode test'));
});

test('only the plugin docs check is told what to compare with', () => {
  const withBase = plan(['docs/plugins/README.md'], 'abc').filter(([, , , extra]) => extra);
  assert.deepEqual(withBase.map(([name, , , extra]) => [name, extra]), [['plugin docs checks', { GOLPO_DOCS_BASE: 'abc' }]]);
});

test('a committed documentation change is accepted', (t) => {
  const { put, git, run } = repo(t);
  put('docs/a.md', 'b\n');
  git('commit', '-qam', 'docs');
  assert.equal(run().status, 0);
});

test('refuses code: committed, uncommitted, untracked, deleted, and moved into docs/', (t) => {
  const cases = [
    ({ put, git }) => { put('lib/code.dart', 'y\n'); git('commit', '-qam', 'code'); },
    ({ put }) => put('lib/code.dart', 'y\n'),
    ({ put }) => put('lib/new.dart', 'y\n'),
    ({ git }) => git('rm', '-q', 'lib/code.dart'),
    ({ git }) => git('mv', 'lib/code.dart', 'docs/code.md'),
  ];
  for (const change of cases) {
    const r = repo(t);
    r.put('docs/a.md', 'b\n');
    change(r);
    const out = r.run();
    assert.equal(out.status, 2, change.toString());
    assert.match(out.stderr, /not documentation only/);
  }
});

test('refuses when nothing changed, so an empty run is never a pass', (t) => {
  const out = repo(t).run();
  assert.equal(out.status, 2);
  assert.match(out.stderr, /nothing was checked/);
});
