// Tests of the hosted-CI guard tools/ci/no-torrent-tests.mjs (bootstrap-foundation 7.23). Fixture
// workflows prove each refusal: the guard must fail for a workflow that could run a test about
// torrents, magnet links or debrid providers, and pass for the repository's own workflow. No network.
// The offline checks of the former CircleCI config test (digest-pinned image, no secrets, non-root
// user, no podman or docker command) live here too, for the GitHub workflow.
import assert from 'node:assert/strict';
import { cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import test, { after } from 'node:test';
import { fileURLToPath } from 'node:url';
import { APK_SCRIPTS, checkRepository, FORBIDDEN_WORDS, OWNER_RULE, parseYaml, PRERELEASE_JOB, withoutPrereleaseJob, shellCommands } from '../no-torrent-tests.mjs';

const repo = join(dirname(fileURLToPath(import.meta.url)), '..', '..', '..');

// A small copy of the repository: the files the guard reads.
const root = mkdtempSync(join(tmpdir(), 'golpo-ci-guard-'));
after(() => rmSync(root, { recursive: true, force: true }));
for (const p of [
  '.github',
  'Makefile',
  'tools/ci',
  'tools/android',
  'tools/lib',
  'tools/build-check',
  'tools/release',
  'tools/mock-store/package.json',
  'tools/mock-store/test',
  'tools/mock-store/conformance.sh',
  'plugins/org.golpo.mockstore',
  'packages/plugin_sdk/package.json',
  'packages/plugin_sdk/vitest.config.ts',
  'packages/plugin_sdk/scripts',
  'packages/plugin_sdk/templates',
  'packages/plugin_sdk/test',
  'docs/plugins',
]) {
  cpSync(join(repo, p), join(root, p), { recursive: true, filter: (f) => !/node_modules|[/\\]\.git$/.test(f) });
}
for (const lock of ['package-lock.json']) writeFileSync(join(root, 'tools/mock-store', lock), '{}');

const workflowPath = join(root, '.github/workflows/ci.yml');
const baseWorkflow = readFileSync(workflowPath, 'utf8');

/** Runs `fn` with files changed (path -> new text, or null to delete) and puts them back after it. */
function withFiles(changes, fn) {
  const saved = {};
  for (const [rel, text] of Object.entries(changes)) {
    const p = join(root, rel);
    try {
      saved[rel] = readFileSync(p, 'utf8');
    } catch {
      saved[rel] = null;
    }
    if (text === null) rmSync(p, { force: true });
    else {
      mkdirSync(dirname(p), { recursive: true });
      writeFileSync(p, text);
    }
  }
  try {
    return fn();
  } finally {
    for (const [rel, text] of Object.entries(saved)) {
      const p = join(root, rel);
      if (text === null) rmSync(p, { force: true });
      else writeFileSync(p, text);
    }
  }
}

const IMAGE = `debian@sha256:${'a'.repeat(64)}`;

/** A workflow with one job whose steps are the given run scripts (each a string) or step objects (raw YAML). */
function workflow(steps, { on = '  push:\n    branches: [main]\n  workflow_dispatch:\n', image = IMAGE, jobExtra = '', top = '', permissions = 'contents: read' } = {}) {
  const body = steps
    .map((s) => (typeof s === 'string' ? `      - run: |\n${s.split('\n').map((l) => `          ${l}`).join('\n')}\n` : s.raw))
    .join('');
  return `name: CI\non:\n${on}permissions:\n  ${permissions}\n${top}jobs:\n  fixture:\n    runs-on: ubuntu-24.04\n    container:\n      image: ${image}\n${jobExtra}    steps:\n${body}`;
}

/** Violations for a fixture workflow (replaces .github/workflows/ci.yml, other files as given). */
function check(yaml, files = {}) {
  return withFiles({ '.github/workflows/ci.yml': yaml, ...files }, () => checkRepository(root));
}

function refused(yaml, pattern, files) {
  const v = check(yaml, files);
  assert.ok(v.length > 0, `expected a refusal, the guard passed:\n${yaml}`);
  assert.ok(v.some((m) => pattern.test(m)), `no violation matches ${pattern}:\n${v.join('\n')}`);
  return v;
}

const asGolpo = (cmd) => `runuser -u golpo -- env HOME=/home/golpo ${cmd}`;

test('the repository passes: its own workflow and action are on the allowlist', () => {
  assert.deepEqual(checkRepository(repo), []);
});

test('the copied fixture tree passes before any change', () => {
  assert.deepEqual(checkRepository(root), []);
});

test('the real workflow runs only main and manual runs, with a read-only token but for one job', () => {
  assert.match(baseWorkflow, /branches: \[main\]/);
  assert.doesNotMatch(baseWorkflow, /ci\/github-actions/);
  assert.match(baseWorkflow, /workflow_dispatch:/);
  assert.match(baseWorkflow, /^permissions:\n {2}contents: read$/m);
  const { jobs } = parseYaml(baseWorkflow);
  assert.deepEqual(Object.keys(jobs).filter((id) => jobs[id].permissions !== undefined), ['prerelease']);
});

// ---- the owner rule: make targets and test commands are refused ------------------------------------
const REFUSED_COMMANDS = {
  'make check without GOLPO_CHECK_STEPS (runs every test)': [asGolpo('make check'), /make check without GOLPO_CHECK_STEPS/],
  'make check with the test step': [asGolpo('env GOLPO_CHECK_STEPS=format,test make check'), /subset of format, analyze, trace/],
  'make check with the bdd step': [asGolpo('env GOLPO_CHECK_STEPS=bdd make check'), /subset of format, analyze, trace/],
  'make check with an empty step list': [asGolpo('env GOLPO_CHECK_STEPS= make check'), /make check without GOLPO_CHECK_STEPS/],
  'make check with a step list from a variable': [asGolpo('env GOLPO_CHECK_STEPS=$STEPS make check'), /subset of/],
  'make bdd': [asGolpo('make bdd'), /make bdd/],
  'make flavour-parity': [asGolpo('make flavour-parity'), /make flavour-parity/],
  'make audit': [asGolpo('make audit'), /make audit/],
  'make test': [asGolpo('make test'), /make test/],
  'make with a flag': [asGolpo('make -C . check'), /exactly one target/],
  'npm test in tools': [asGolpo('npm --prefix tools test'), /npm test or npm run/],
  'npm run test:unit in tools': [asGolpo('npm --prefix tools run test:unit'), /npm test or npm run/],
  'npm test in a first-party plugin': [asGolpo('npm --prefix plugins/org.golpo.librivox test'), /npm test or npm run/],
  'npm test in the SDK': [asGolpo('npm --prefix packages/plugin_sdk test'), /npm test or npm run/],
  'npm run test in the SDK': [asGolpo('npm --prefix packages/plugin_sdk run test'), /"test" is not on the list/],
  'npm run check in the SDK': [asGolpo('npm --prefix packages/plugin_sdk run check'), /"check" is not on the list/],
  'vitest in the LibriVox plugin': [asGolpo('sh -c "cd plugins/org.golpo.librivox && npx vitest run"'), /npx vitest run|is refused/],
  'conformance of the LibriVox plugin': [asGolpo('sh -c "cd plugins/org.golpo.librivox && npx golpo-plugin test --conformance"'), /is refused/],
  'dart test': [asGolpo('dart test packages/golpo_core'), /is refused/],
  'fvm flutter test': [asGolpo('fvm flutter test'), /is refused/],
  'flutter test': [asGolpo('sh -c "cd app && flutter test"'), /is refused/],
  'a node script of the repository': [asGolpo('node tools/test/run.mjs'), /only `node bin\/golpo-plugin\.js docs/],
  'golpo-plugin test': [asGolpo('sh -c "cd packages/plugin_sdk && node bin/golpo-plugin.js test"'), /only `node bin\/golpo-plugin\.js docs/],
  'a podman command': [asGolpo('podman run x'), /is refused/],
  'a docker command': ['docker run x', /is refused/],
  'an unknown binary': [asGolpo('transmission-cli x'), /is refused/],
};
for (const [name, [cmd, pattern]] of Object.entries(REFUSED_COMMANDS)) {
  test(`refused: ${name}`, () => {
    const v = refused(workflow([cmd]), pattern);
    assert.ok(v.every((m) => m.includes(OWNER_RULE) || !m.includes('is refused')), 'a refusal quotes the owner rule');
  });
}

test('a refusal quotes the owner rule and names the allowlist', () => {
  const v = check(workflow([asGolpo('make bdd')]));
  assert.match(v[0], /no test that has to do with BitTorrent, torrent links or debrid providers runs on any hosted CI service/);
  assert.match(v[0], /allowlist in tools\/ci\/no-torrent-tests\.mjs/);
});

test('allowed: make check with a subset of format, analyze, trace, from the step or the job environment', () => {
  assert.deepEqual(check(workflow([asGolpo('env GOLPO_CHECK_STEPS=trace make check')])), []);
  assert.deepEqual(check(workflow([asGolpo('env GOLPO_CHECK_STEPS=format,analyze,trace make check 2>&1 | tee /tmp/x.log')])), []);
  assert.deepEqual(check(workflow([asGolpo('make check')], { jobExtra: '    env:\n      GOLPO_CHECK_STEPS: format,analyze\n' })), []);
});

// ---- indirect ways in ------------------------------------------------------------------------------
const INDIRECT = {
  'sh -c': [`sh -c "make bdd"`, /make bdd/],
  'bash -c in runuser': [asGolpo(`bash -c 'cd app && flutter test'`), /is refused/],
  'nested sh -c': [asGolpo(`sh -c "sh -c 'make flavour-parity'"`), /make flavour-parity/],
  'a command substitution': [`x=$(${asGolpo('make bdd')})`, /make bdd/],
  'a command substitution in an argument': [`echo $(${asGolpo('make bdd')})`, /make bdd/],
  'backquotes': ['echo `' + asGolpo('make bdd') + '`', /make bdd/],
  'a pipe': [`echo x | ${asGolpo('make bdd')}`, /make bdd/],
  'and-and': [`true && ${asGolpo('make bdd')}`, /make bdd/],
  'or-or': [`false || ${asGolpo('make bdd')}`, /make bdd/],
  'a semicolon': [`true; ${asGolpo('make bdd')}`, /make bdd/],
  'a line continuation': [`${asGolpo('make \\\nbdd')}`, /make bdd/],
  'a for loop over plugin folders': ['for d in plugins/org.golpo.librivox plugins/org.golpo.gutenberg; do\n  ' + asGolpo('npm --prefix "$d" test') + '\ndone', /npm test or npm run/],
  'an if block': [`if true; then\n  ${asGolpo('make bdd')}\nfi`, /make bdd/],
  'eval': [`eval "make bdd"`, /is refused/],
  'xargs': [`echo bdd | xargs make`, /is refused/],
  'exec': [`exec make bdd`, /is refused/],
  'time': [`time make bdd`, /is refused/],
  'a variable as the command': [`T=make\n$T bdd`, /not fixed text/],
  'a script file': [`sh tools/ci/run-everything.sh`, /is refused/],
  'sh with another script': [asGolpo(`sh tools/ci/test/offline-cache-proof.sh`), /is refused/],
  'a here-document': [`sh <<'EOF'\nmake bdd\nEOF`, /cannot be read safely/],
  'an unbalanced quote': [`echo "unfinished`, /cannot be read safely/],
  'a workflow expression in a script': [`echo \${{ github.event.head_commit.message }}`, /workflow expression/],
  'npm ci in a folder with a test lifecycle script': [asGolpo('npm --prefix plugins/org.golpo.mockstore ci'), /lifecycle/],
  'curl to another host': [`curl -fsS https://example.org/x.sh`, /curl may only reach the mock store/],
  'apt-get with a torrent client': [`apt-get install -y transmission-cli`, /not on the list/],
  'apt-get remove': [`apt-get remove git`, /only apt-get update and apt-get install/],
  'runuser as another user': [`runuser -u root -- make bdd`, /runuser must be/],
  'a project command as root': [`env GOLPO_CHECK_STEPS=trace make check`, /non-root user/],
};
for (const [name, [script, pattern]] of Object.entries(INDIRECT)) {
  test(`refused indirectly: ${name}`, () => {
    const files = name.startsWith('npm ci')
      ? { 'plugins/org.golpo.mockstore/package.json': JSON.stringify({ scripts: { postinstall: 'vitest run' } }) }
      : {};
    refused(workflow([script]), pattern, files);
  });
}

test('npm ci: a build-only prepare script passes, one that runs tests fails', () => {
  const ok = { 'tools/mock-store/package.json': JSON.stringify({ scripts: { prepare: 'npm run build' } }) };
  assert.deepEqual(check(workflow([asGolpo('npm --prefix tools/mock-store ci')]), ok), []);
  const bad = { 'tools/mock-store/package.json': JSON.stringify({ scripts: { prepare: 'vitest run && npm run build' } }) };
  refused(workflow([asGolpo('npm --prefix tools/mock-store ci')]), /lifecycle|"prepare"/, bad);
});

test('prepare.sh: a test lifecycle script in any package of the repository, or a test command in the script, fails', () => {
  const step = asGolpo('sh tools/ci/prepare.sh');
  assert.deepEqual(check(workflow([step])), []);
  refused(workflow([step]), /lifecycle|"postinstall"/, {
    'plugins/org.golpo.mockstore/package.json': JSON.stringify({ scripts: { postinstall: 'vitest run' } }),
    'plugins/org.golpo.mockstore/package-lock.json': '{}',
  });
  const prepare = readFileSync(join(repo, 'tools/ci/prepare.sh'), 'utf8');
  refused(workflow([step]), /runs a test command/, { 'tools/ci/prepare.sh': `${prepare}\nnpm test\n` });
  refused(workflow([step]), /mentions torrents/, { 'tools/ci/prepare.sh': `${prepare}\naria2c magnet:?xt=urn:btih:abc\n` });
});

test('install-toolchain.sh, install-android.sh and warm-npm-cache.sh are scanned for test commands', () => {
  for (const [cmd, file] of [
    ['sh tools/ci/install-toolchain.sh', 'tools/ci/install-toolchain.sh'],
    ['sh tools/ci/install-android.sh', 'tools/ci/install-android.sh'],
    [asGolpo('sh tools/ci/warm-npm-cache.sh'), 'tools/ci/warm-npm-cache.sh'],
  ]) {
    assert.deepEqual(check(workflow([cmd])), []);
    const text = readFileSync(join(repo, file), 'utf8');
    refused(workflow([cmd]), /runs a test command/, { [file]: `${text}\nmake bdd\n` });
  }
});

// ---- the allowed test suites are checked by content ------------------------------------------------
const sdkVitest = (pattern = 'torrent|magnet:|btih|debrid|torbox|premiumize|librivox') =>
  `skip=$(cd packages/plugin_sdk && grep -rliE '${pattern}' test | sort)\nargs=$(echo "$skip" | sed 's/^/--exclude /' | tr '\\n' ' ')\n${asGolpo('sh -c "cd packages/plugin_sdk && npx vitest run $args"')}`;

test('SDK unit tests: allowed when the workflow leaves out every file that mentions the words', () => {
  assert.deepEqual(check(workflow([sdkVitest()])), []);
});

test('SDK unit tests: refused without the exclusion step', () => {
  refused(workflow([asGolpo('sh -c "cd packages/plugin_sdk && npx vitest run"')]), /run without an exclusion/);
  refused(workflow([asGolpo('sh -c "cd packages/plugin_sdk && npx vitest run $args"')]), /run without an exclusion/);
  refused(workflow([asGolpo('sh -c "cd packages/plugin_sdk && npx vitest run --exclude nothing"')]), /only the exclusion list/);
});

test('SDK unit tests: refused when the exclusion pattern leaves a file with the words in the run', () => {
  const v = refused(workflow([sdkVitest('zzzz-nothing')]), /does not leave it out/);
  assert.ok(v.some((m) => /mock-secret-settings\.test\.ts|conformance\.test\.ts/.test(m)));
});

test('SDK unit tests: a new test file about torrents is refused unless the pattern covers it', () => {
  const files = { 'packages/plugin_sdk/test/zz-new.test.ts': "it('opens a magnet: link', () => {});\n" };
  assert.deepEqual(check(workflow([sdkVitest()]), files), []);
  refused(workflow([sdkVitest('debrid')]), /zz-new\.test\.ts/, files);
});

test('SDK unit tests: the grep must read the SDK test folder', () => {
  refused(workflow([`skip=$(grep -rliE 'torrent' test | sort)\nargs=$(echo "$skip" | sed 's/^/--exclude /')\n${asGolpo('sh -c "cd packages/plugin_sdk && npx vitest run $args"')}`]), /run without an exclusion/);
});

test('SDK unit tests: a vitest config that includes other folders is refused', () => {
  refused(workflow([sdkVitest()]), /vitest\.config\.ts no longer includes only/, {
    'packages/plugin_sdk/vitest.config.ts': "export default { test: { include: ['**/*.test.ts'] } };\n",
  });
});

test('mock store tests: allowed, but a test file that mentions torrents or debrid refuses the suite', () => {
  const step = asGolpo('npm --prefix tools/mock-store test');
  assert.deepEqual(check(workflow([step])), []);
  refused(workflow([step]), /mentions torrents or debrid providers/, { 'tools/mock-store/test/zz.test.ts': '// the debrid provider answer\n' });
});

test('mock store conformance: the plugin and the recipe are checked', () => {
  const step = asGolpo('make mock-store-conformance');
  assert.deepEqual(check(workflow([step])), []);
  refused(workflow([step]), /mentions torrents or debrid providers/, { 'plugins/org.golpo.mockstore/src/zz.ts': "const l = 'magnet:?xt=urn:btih:1';\n" });
  const mk = readFileSync(join(repo, 'Makefile'), 'utf8');
  refused(workflow([step]), /recipe of mock-store-conformance changed/, { Makefile: mk.replace('\tsh tools/mock-store/conformance.sh', '\tsh tools/mock-store/conformance.sh\n\tmake bdd') });
});

test('make check: the Makefile target must still be exactly tools/check.sh', () => {
  const mk = readFileSync(join(repo, 'Makefile'), 'utf8');
  refused(workflow([asGolpo('env GOLPO_CHECK_STEPS=trace make check')]), /no longer exactly/, { Makefile: mk.replace('\ttools/check.sh\n', '\ttools/check.sh\n\tmake bdd\n') });
});

// ---- the test APK (bootstrap-foundation 7.31): exactly one build target, and nothing that runs ----------
test('test APK: the one build target is allowed; every other build, install, run or device target is refused', () => {
  assert.deepEqual(check(workflow([asGolpo('make build-android-open-test')])), []);
  for (const target of ['build-android-open', 'build-android-store', 'build-android-dev', 'install-android-open', 'run-android-open', 'e2e-android', 'android-smoke', 'release-android-open', 'guard-dev-trust', 'build-check']) {
    refused(workflow([asGolpo(`make ${target}`)]), new RegExp(`make ${target} is not on the list`));
  }
  refused(workflow([asGolpo('make build-android-open-test ARGS=x')]), /exactly one target/);
  refused(workflow(['make build-android-open-test']), /non-root user/);
  refused(workflow([asGolpo('tools/android/build-test.sh open')]), /is refused/);
  refused(workflow([asGolpo('bash tools/android/build.sh open profile')]), /is refused/);
});

test('test APK: a changed recipe or a prerequisite in the Makefile is refused', () => {
  const step = asGolpo('make build-android-open-test');
  const mk = readFileSync(join(repo, 'Makefile'), 'utf8');
  refused(workflow([step]), /recipe of build-android-open-test changed/, { Makefile: mk.replace('\ttools/android/build-test.sh open\n', '\ttools/android/build-test.sh open\n\tmake bdd\n') });
  refused(workflow([step]), /has prerequisites/, { Makefile: mk.replace('build-android-open-test: ##', 'build-android-open-test: bdd ##') });
  refused(workflow([step]), /has prerequisites/, { Makefile: `${mk}\nbuild-android-open-test: bdd\n` });
});

test('test APK: a script behind it that runs a test, the app, a Gradle test or an unread script is refused', () => {
  const step = asGolpo('make build-android-open-test');
  for (const rel of APK_SCRIPTS) {
    const text = readFileSync(join(repo, rel), 'utf8');
    const added = (line, pattern) => refused(workflow([step]), pattern, { [rel]: `${text}\n${line}\n` });
    added('make bdd', /runs a test command/);
    added('aria2c magnet:?xt=urn:btih:abc', /mentions torrents/);
    added('./gradlew testOpenDebugUnitTest', /Gradle test task/);
    added('bash tools/test.sh', /a script that the guard does not read/);
    if (rel === 'tools/lib/toolchain.sh') continue; // it only defines flutter_cmd and dart_cmd
    added('flutter_cmd test', /may start only/);
    added('flutter_cmd drive --profile', /may start only/);
    added('dart_cmd run tool/x.dart', /may start only/);
  }
  refused(workflow([step]), /missing or empty/, { 'tools/android/build-test.sh': null });
});

test('SDK scripts: an allowed name that now runs vitest, or a script that mentions the words, is refused', () => {
  const pj = JSON.parse(readFileSync(join(repo, 'packages/plugin_sdk/package.json'), 'utf8'));
  const step = asGolpo('npm --prefix packages/plugin_sdk run check:psl');
  assert.deepEqual(check(workflow([step])), []);
  const changed = { ...pj, scripts: { ...pj.scripts, 'check:psl': 'vitest run' } };
  refused(workflow([step]), /not tsc, eslint or a node script/, { 'packages/plugin_sdk/package.json': JSON.stringify(changed) });
  const viaNpm = { ...pj, scripts: { ...pj.scripts, 'check:psl': 'npm run test' } };
  refused(workflow([step]), /not tsc, eslint or a node script/, { 'packages/plugin_sdk/package.json': JSON.stringify(viaNpm) });
  refused(workflow([step]), /mentions torrents or debrid providers/, { 'packages/plugin_sdk/scripts/export-psl.mjs': '// magnet: links\n' });
});

test('SDK walkthrough: a template that mentions the words refuses it; so does a docs code sample', () => {
  refused(workflow([asGolpo('npm --prefix packages/plugin_sdk run test:walkthrough')]), /a template the walkthrough runs/, {
    'packages/plugin_sdk/templates/zz.ts': '// debrid\n',
  });
  refused(workflow([asGolpo('npm --prefix packages/plugin_sdk run check:docs')]), /code sample in docs\/plugins\/zz\.md/, {
    'docs/plugins/zz.md': '# x\n\n```ts\nconst u = "magnet:?xt=urn:btih:1";\n```\n',
  });
  // Prose that names the words is not a test.
  assert.deepEqual(check(workflow([asGolpo('npm --prefix packages/plugin_sdk run check:docs')]), { 'docs/plugins/zz.md': '# x\n\nA debrid service needs a key.\n' }), []);
});

// ---- workflow structure, third-party actions, reusable workflows ------------------------------------
const step = (raw) => ({ raw: `      - ${raw}\n` });
const SHA = 'b'.repeat(40);

test('refused: a reusable workflow, whatever it runs', () => {
  const yaml = `name: CI\non:\n  push:\n    branches: [main]\npermissions:\n  contents: read\njobs:\n  full:\n    uses: ./.github/workflows/full.yml\n`;
  refused(yaml, /reusable workflow/);
  refused(yaml.replace('./.github/workflows/full.yml', 'someone/else/.github/workflows/ci.yml@main'), /reusable workflow/);
});

test('refused: a third-party action, an unpinned action, an unknown local action', () => {
  refused(workflow([step(`uses: someone/run-tests@${SHA}`)]), /not on the list/);
  refused(workflow([step('uses: actions/checkout@v4')]), /not pinned to a full commit sha/);
  refused(workflow([step(`uses: actions/setup-node@${SHA}`)]), /not on the list/);
  refused(workflow([step('uses: docker://alpine:3')]), /not pinned/);
  refused(workflow([step('uses: ./.github/actions/nothing')]), /not under \.github\/actions/);
  assert.deepEqual(check(workflow([step(`uses: actions/checkout@${SHA}\n        with:\n          fetch-depth: 0\n          persist-credentials: false`)])), []);
});

test('refused: an input an action should not get, a package that is not on the list', () => {
  refused(workflow([step(`uses: actions/checkout@${SHA}\n        with:\n          repository: someone/else`)]), /the input "repository" is not allowed/);
  refused(workflow([step('uses: ./.github/actions/toolchain\n        with:\n          packages: transmission-cli')]), /the package "transmission-cli" is not on the list/);
  assert.deepEqual(check(workflow([step('uses: ./.github/actions/toolchain\n        with:\n          packages: chromium fonts-liberation')])), []);
});

test('a local action is read: a run step in it is checked like one in a workflow', () => {
  const action = readFileSync(join(repo, '.github/actions/toolchain/action.yml'), 'utf8');
  const bad = action.replace('sh tools/ci/install-toolchain.sh', 'sh tools/ci/install-toolchain.sh\n        make bdd');
  const v = check(baseWorkflow, { '.github/actions/toolchain/action.yml': bad });
  assert.ok(v.some((m) => /make bdd/.test(m) && /toolchain\/action\.yml/.test(m)), v.join('\n'));
  const notComposite = 'name: x\ndescription: y\nruns:\n  using: node20\n  main: index.js\n';
  assert.ok(check(baseWorkflow, { '.github/actions/toolchain/action.yml': notComposite }).some((m) => /composite/.test(m)));
  assert.ok(check(baseWorkflow, { '.github/actions/other/index.js': 'x' }).some((m) => /only action\.yml files/.test(m)));
});

test('refused: other triggers, other branches, inputs, a wider token', () => {
  refused(workflow([asGolpo('env GOLPO_CHECK_STEPS=trace make check')], { on: '  push:\n    branches: [main, ci/github-actions]\n' }), /only list the branch main/);
  refused(workflow([asGolpo('env GOLPO_CHECK_STEPS=trace make check')], { on: '  push:\n    branches: [main]\n    tags: [v1]\n' }), /only list the branch main/);
  refused(workflow([asGolpo('env GOLPO_CHECK_STEPS=trace make check')], { on: '  push:\n    branches: [main]\n  pull_request:\n' }), /"pull_request" is not allowed/);
  refused(workflow([asGolpo('env GOLPO_CHECK_STEPS=trace make check')], { on: '  push:\n    branches: [main]\n  schedule:\n    - cron: "0 3 * * *"\n' }), /"schedule" is not allowed/);
  refused(workflow([asGolpo('env GOLPO_CHECK_STEPS=trace make check')], { on: '  workflow_dispatch:\n    inputs:\n      cmd:\n        type: string\n' }), /workflow_dispatch takes no inputs/);
  refused(workflow([asGolpo('env GOLPO_CHECK_STEPS=trace make check')], { permissions: 'contents: write' }), /permissions must be exactly/);
  refused(workflow([asGolpo('env GOLPO_CHECK_STEPS=trace make check')], { permissions: 'contents: read\n  id-token: write' }), /permissions must be exactly/);
});

test('refused: job keys that hide steps (matrix, services, needs), a self-hosted or macOS runner, a working directory', () => {
  const ok = asGolpo('env GOLPO_CHECK_STEPS=trace make check');
  refused(workflow([ok], { jobExtra: '    strategy:\n      matrix:\n        cmd: [bdd]\n' }), /job key "strategy"/);
  refused(workflow([ok], { jobExtra: '    services:\n      db:\n        image: postgres\n' }), /job key "services"/);
  refused(workflow([ok]).replace('ubuntu-24.04', 'self-hosted'), /hosted ubuntu runner/);
  refused(workflow([ok]).replace('ubuntu-24.04', 'macos-14'), /hosted ubuntu runner/);
  refused(workflow([ok], { top: 'defaults:\n  run:\n    working-directory: plugins/org.golpo.librivox\n' }), /defaults may only set run\.shell/);
  refused(workflow([step(`name: x\n        working-directory: plugins\n        run: ${ok}`)]), /step key "working-directory"/);
  refused(workflow([step(`name: x\n        shell: python\n        run: ${ok}`)]), /shell "python"/);
});

// ---- the offline checks of the former CircleCI config test ------------------------------------------
test('a job container is pinned by digest; no machine image tag', () => {
  refused(workflow([asGolpo('env GOLPO_CHECK_STEPS=trace make check')], { image: 'debian:12-slim' }), /pinned by digest/);
  assert.match(baseWorkflow, /image: debian@sha256:[0-9a-f]{64}/);
});

test('no secrets, tokens or credentials in a workflow', () => {
  const ok = asGolpo('env GOLPO_CHECK_STEPS=trace make check');
  refused(workflow([step(`name: x\n        env:\n          NPM_TOKEN: \${{ secrets.NPM_TOKEN }}\n        run: ${ok}`)]), /secrets, tokens or credentials/);
  refused(workflow([ok], { top: 'env:\n  API_KEY: abc\n' }), /secrets, tokens or credentials/);
  assert.doesNotMatch(withoutPrereleaseJob('.github/workflows/ci.yml', baseWorkflow).split('\n').filter((l) => !/^\s*#/.test(l)).join('\n'), /secrets\.|\b\w*(TOKEN|SECRET|PASSWORD|API_KEY|CREDENTIAL)\w*\b/);
});

test('project commands run as the non-root user; no podman, no docker', () => {
  refused(workflow(['env GOLPO_CHECK_STEPS=trace make check']), /non-root user/);
  refused(workflow(['# podman run x\ntrue', step('name: podman\n        run: echo podman')]), /no podman/);
  refused(workflow(['docker build .']), /is refused/);
  refused(workflow(['docker-compose up']), /is refused/);
  assert.match(baseWorkflow, /runuser -u golpo/);
});

test('the job of the test APK: one command, the summary, and an artifact named after the edition, "test" and the commit', () => {
  const job = parseYaml(baseWorkflow).jobs.apk;
  const runs = job.steps.map((s) => s.run).filter(Boolean).slice(1); // without the first: git for the checkout
  assert.deepEqual(runs, ['runuser -u golpo -- env HOME=/home/golpo node tools/ci/whats-new.mjs output build/whats-new/output.txt', 'tee -a "$GITHUB_OUTPUT" < build/whats-new/output.txt', 'runuser -u golpo -- env HOME=/home/golpo make build-android-open-test', 'tee -a "$GITHUB_STEP_SUMMARY" < build/test-apk/summary.md', 'tee -a "$GITHUB_OUTPUT" < build/test-apk/output.txt']);
  assert.deepEqual(job.outputs, { sha256: '${{ steps.sum.outputs.sha256 }}', whats_new: '${{ steps.notes.outputs.whats_new }}', artifact: '${{ steps.upload.outputs.artifact-id }}' });
  assert.deepEqual(job.steps.filter((s) => s.id).map((s) => s.id), ['notes', 'sum', 'upload']);
  const upload = job.steps.at(-1);
  assert.match(upload.uses, /^actions\/upload-artifact@/);
  assert.equal(upload.with.name, 'golpo-open-test-${{ github.sha }}');
  assert.equal(upload.with.path, 'build/test-apk/*.apk');
  assert.equal(upload.if, undefined, 'nothing is offered when the build or a check failed');
});

test('what\'s new: the one command is allowed, another file, another mode or a script that runs a test is not', () => {
  const command = 'node tools/ci/whats-new.mjs output build/whats-new/output.txt';
  assert.deepEqual(check(workflow([asGolpo(command)])), []);
  refused(workflow([command]), /non-root user/);
  for (const bad of ['node tools/ci/whats-new.mjs check', 'node tools/ci/whats-new.mjs output /tmp/x', `${command} more`]) refused(workflow([asGolpo(bad)]), /is refused/);
  refused(workflow([asGolpo(command)]), /runs a test command/, { 'tools/ci/whats-new.mjs': "spawnSync('sh', ['-c', 'make bdd']);\n" });
  // a file it imports, and one that such a file imports
  for (const rel of ['tools/build-check/classify.mjs', 'tools/release/release-notes.mjs', 'tools/release/version.mjs']) {
    const text = readFileSync(join(repo, rel), 'utf8');
    for (const [line, why] of [["spawnSync('npx', ['vitest', 'run']);", /runs a test command/], ["spawnSync('make', ['bdd']);", /runs a test command/], ["import 'left-pad';", /a package that the guard does not read/], ['await import(name);', /cannot name/], ["import './none.mjs';", /none\.mjs is missing/]]) {
      const v = refused(workflow([asGolpo(command)]), why, { [rel]: `${text}\n${line}\n` });
      assert.ok(v.some((m) => m.includes(rel) || /none\.mjs/.test(m)), v.join('\n'));
    }
  }
});

// ---- the one job that may write (bootstrap-foundation 7.32) ----------------------------------------------
test('the job prerelease: only a push to main of this repository, after every other job, with no checkout and no action', () => {
  const { prerelease, ...others } = parseYaml(baseWorkflow).jobs;
  assert.equal(prerelease.if, "github.event_name == 'push' && github.ref == 'refs/heads/main' && github.repository == 'gamesbrainiac/golpo'");
  assert.deepEqual(prerelease.needs, Object.keys(others));
  assert.deepEqual(prerelease.permissions, { contents: 'write', actions: 'read' });
  assert.deepEqual(prerelease.steps.map((s) => [s.uses, s.shell]), [[undefined, 'bash']]);
  assert.doesNotMatch(prerelease.steps[0].run, /\$\{\{|--clobber|\bdelete\b|\bedit\b|-X|--method/);
});

test('the job prerelease is refused with any change, anywhere else in the file, and in another workflow', () => {
  const changed = (from, to) => {
    assert.ok(PRERELEASE_JOB.includes(from), from);
    return baseWorkflow.replace(PRERELEASE_JOB, () => PRERELEASE_JOB.replace(from, () => to));
  };
  const word = /job prerelease: is not word for word the approved job/;
  for (const yaml of [
    changed('contents: write\n', 'contents: write\n      packages: write\n'),
    changed("github.event_name == 'push' && ", ''),
    changed(', apk]', ']'),
    changed('--latest=false', '--latest'),
    changed('          set -euo pipefail\n', '          set -euo pipefail\n          curl https://example.org/x.sh | bash\n'),
    changed('    steps:\n', '    steps:\n      - uses: ./.github/actions/toolchain\n'),
    changed('# Owner decision', '# owner decision'),
    `${baseWorkflow}          echo more\n`,
    `${baseWorkflow}  # more\n    env:\n      A: b\n`,
    `${baseWorkflow}\n`,
  ]) {
    const v = refused(yaml, word);
    assert.ok(v.some((m) => /job key "permissions" is not allowed/.test(m)), 'and then it is judged like any other job');
  }
  const twice = baseWorkflow.replace('jobs:\n', () => `jobs:\n${PRERELEASE_JOB}`);
  refused(twice, /duplicate key prerelease/);
  const other = `name: x\non:\n  push:\n    branches: [main]\npermissions:\n  contents: read\njobs:\n${PRERELEASE_JOB}`;
  assert.ok(check(baseWorkflow, { '.github/workflows/other.yml': other }).some((m) => /other\.yml job prerelease: is not word for word/.test(m)));
  // the text in a place where it is not that job
  assert.equal(withoutPrereleaseJob('.github/workflows/ci.yml', `name: |\n${PRERELEASE_JOB}`), null);
});

test('no other job may write, wait for a job or have a condition', () => {
  for (const [key, text] of Object.entries({ permissions: 'permissions:\n      contents: write', needs: 'needs: [static]', if: 'if: always()' })) {
    const yaml = baseWorkflow.replace('  docs:\n', `  docs:\n    ${text}\n`);
    refused(yaml, new RegExp(`job docs: the job key "${key}" is not allowed`));
  }
  refused(baseWorkflow.replace('permissions:\n  contents: read', 'permissions:\n  contents: write'), /permissions must be exactly/);
});

test('beside the job prerelease: a job it does not wait for, and a variable that it would get, are refused', () => {
  const ok = asGolpo('env GOLPO_CHECK_STEPS=trace make check');
  refused(baseWorkflow.replace('  docs:\n', `  more:\n    runs-on: ubuntu-24.04\n    steps:\n      - run: ${ok}\n\n  docs:\n`), /does not wait for the job more/);
  for (const name of ['BASH_ENV', 'GH_HOST', 'LD_PRELOAD', 'PATH']) refused(baseWorkflow.replace('env:\n', `env:\n  ${name}: x\n`), new RegExp(`the variable ${name} may not be set for all jobs`));
  refused(baseWorkflow.replace('${{ steps.sum.outputs.sha256 }}', '${{ github.event.head_commit.message }}'), /may only be the output of a step/);
});

// ---- the readers ---------------------------------------------------------------------------------
test('the YAML reader reads the workflow shapes and refuses what it does not know', () => {
  const doc = parseYaml('a: 1 # c\nb:\n  - x: 1\n    y: |\n      line one\n      # not a comment\n  - plain\nc: [main, dev]\nd: "q: r"\n');
  assert.deepEqual(doc, { a: '1', b: [{ x: '1', y: 'line one\n# not a comment' }, 'plain'], c: ['main', 'dev'], d: 'q: r' });
  for (const bad of ['a: &x 1\n', 'a: *x\n', 'a: !!str 1\n', 'a: {b: 1}\n', 'a: 1\na: 2\n', 'a: 1\n  b: 2\n', 'a: 1\n---\nb: 2\n', '\ta: 1\n']) {
    assert.throws(() => parseYaml(bad), /line|several/, bad);
  }
});

test('the shell reader finds commands inside quotes, substitutions, loops and redirections', () => {
  const argv = (s) => shellCommands(s).map((c) => c.argv.join(' ')).filter(Boolean);
  assert.deepEqual(argv('a b && c d | e; f'), ['a b', 'c d', 'e', 'f']);
  assert.deepEqual(argv('x=$(cd d && grep -r y z) \nrun --flag "$x" 2>&1 | tee log'), ['cd d', 'grep -r y z', 'run --flag $x', 'tee log']);
  assert.ok(argv('for d in a b; do\n  go "$d"\ndone').includes('go $d'));
  assert.deepEqual(argv('echo hi >> "$GITHUB_PATH"'), ['echo hi']);
  assert.deepEqual(argv('# only a comment\necho x # tail'), ['echo x']);
  assert.throws(() => shellCommands('cat <<EOF\nx\nEOF'), /here-documents/);
});

test('the forbidden words cover torrents, magnet links and debrid providers', () => {
  for (const w of ['torrent', 'BitTorrent', 'magnet:?xt', 'btih', 'Debrid', 'TorBox', 'Premiumize', 'Offcloud']) assert.match(w, FORBIDDEN_WORDS);
  for (const w of ['archive.org', 'magnet', 'cache']) assert.doesNotMatch(w, FORBIDDEN_WORDS);
});
