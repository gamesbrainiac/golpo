// A throwaway repository for the release-prepare tests (task 4.5): its Makefile replaces the slow commands with stubs
// that append their name to `.ran`, so a test sees which ran and in which order. Never the real slow chain.
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { APP_KEYS_FILE, TEST_KEYS_FILE, appKeysText } from '../first-party-packages.mjs';
import { REAL_ROOT } from './android-open-fixture.mjs';

const GIT = ['-c', 'user.name=Test', '-c', 'user.email=test@example.com', '-c', 'commit.gpgsign=false', '-c', 'tag.gpgsign=false'];

/** A public key nobody signs with here (RFC 8032, test vector 1), in the place of the owner's plugin key. */
const PLUGIN_KEY = 'ed25519:11qYAYKxCrfVS_7TyWQHOg7hcvPapiMlrwIaaPcHURo';

/**
 * failing: { target: 'text it prints' } makes that stub print the text and exit 2. pluginKeys: the text of the app's key
 * file, or null for none. pluginProblems: what the check of the bundled plugins finds wrong for a release.
 */
export function createPrepareRepo({ version = '1.4.0', failing = {}, wipInReleased = false, tagIt = true, changelog = true, pluginKeys = appKeysText(PLUGIN_KEY), pluginProblems = [] } = {}) {
  const root = mkdtempSync(join(tmpdir(), 'golpo-prepare-'));
  const git = (...args) => {
    const r = spawnSync('git', ['-C', root, ...GIT, ...args], { encoding: 'utf8' });
    if (r.status !== 0) throw new Error(`git ${args.join(' ')}: ${r.stderr}`);
    return r.stdout.trim();
  };
  git('init', '-q', '-b', 'main');
  const stub = (target) => failing[target] !== undefined
    ? `${target}:\n\t@echo ${target} >> .ran\n\t@echo '${failing[target]}'\n\t@exit 2\n`
    : `${target}:\n\t@echo ${target} >> .ran\n`;
  writeFileSync(join(root, 'Makefile'), ['check', 'flavour-parity', 'coverage', 'audit', 'build'].map(stub).join('\n'));
  mkdirSync(join(root, 'app'));
  writeFileSync(join(root, 'app', 'pubspec.yaml'), `name: golpo\nversion: ${version}+1\n`);
  if (changelog) writeFileSync(join(root, 'CHANGELOG.md'), `# Changelog\n\n## ${version}\n\nThings.\n`);
  mkdirSync(join(root, 'openspec', 'specs', 'library'), { recursive: true });
  writeFileSync(join(root, 'openspec', 'specs', 'library', 'spec.md'), '## Requirements\n\n### Requirement: Shelf\n\n#### Scenario: Adding a book\n- **WHEN** a\n- **THEN** b\n');
  mkdirSync(join(root, 'features', 'library'), { recursive: true });
  writeFileSync(join(root, 'features', 'library', 'shelf.feature'), `@library @domain\nFeature: Shelf\n\n  ${wipInReleased ? '@wip @LIB-999\n  ' : ''}Scenario: Adding a book\n    When a\n    Then b\n`);
  for (const [file, text] of [[TEST_KEYS_FILE, readFileSync(join(REAL_ROOT, TEST_KEYS_FILE), 'utf8')], [APP_KEYS_FILE, pluginKeys]]) {
    mkdirSync(dirname(join(root, file)), { recursive: true });
    if (text !== null) writeFileSync(join(root, file), text);
  }
  // stands for tools/bundle-plugins.sh, whose own tests are in unsigned-plugins.test.mjs
  mkdirSync(join(root, 'tools'));
  writeFileSync(join(root, 'tools', 'bundle-plugins.sh'), `[ "$*" = "--check --release" ] || exit 3\n${pluginProblems.map((p) => `echo 'first-party-packages: ${p}' >&2\n`).join('')}exit ${pluginProblems.length ? 1 : 0}\n`);
  writeFileSync(join(root, '.gitignore'), '.ran\n');
  git('add', '-A');
  git('commit', '-q', '-m', 'chore: start');
  if (tagIt) git('tag', `v${version}`);
  return {
    root,
    git,
    ran: () => { try { return readFileSync(join(root, '.ran'), 'utf8').split('\n').filter(Boolean); } catch { return []; } },
    cleanup: () => rmSync(root, { recursive: true, force: true }),
  };
}

/** A fake releases API on 127.0.0.1: releases = [{ tag_name, assets: [{ name }] }] (any number, paged by 100). */
export async function startFakeApi({ releases = [], status = 200, body } = {}) {
  const requests = [];
  const server = createServer((req, res) => {
    requests.push(req.url);
    res.setHeader('content-type', 'application/json');
    if (status !== 200) { res.statusCode = status; res.end('{}'); return; }
    const url = new URL(req.url, 'http://x');
    const page = Number(url.searchParams.get('page') ?? '1');
    res.end(JSON.stringify(body ?? releases.slice((page - 1) * 100, page * 100)));
  });
  await new Promise((done) => server.listen(0, '127.0.0.1', done));
  return {
    url: `http://127.0.0.1:${server.address().port}`,
    requests,
    close: () => new Promise((done) => server.close(done)),
  };
}
