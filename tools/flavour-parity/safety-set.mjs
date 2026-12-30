// The safety set of the flavour parity run (add-open-distribution task 1.9, OPN-109; open-store-plugins task 3.5;
// build-flavours spec, "Safety behaviour is identical in both flavours"). Both editions install any plugin, so the set
// is the whole of it: the plugin sandbox and its limits, the capability-gated host API, installing from a file, a link,
// a repository, a manifest and the bundled packages, signatures, trust and revocation, the consent screen with the
// unverified warning, updates and removal, and the host-owned spend confirmation. The one difference between the
// editions here is what the first start does with the plugins the app ships; each run proves its own edition's half
// (FIRST_START), and that is not compared.
//
// parity.mjs runs every compared job once per flavour, one process at a time; the jobs of a package that reads no
// edition define (EDITION_FREE_PACKAGES) run once and are not compared. Widen the set freely; narrowing it, or
// adding to EXCLUDED or FLAVOUR_SPECIFIC, needs review. The edition is never a reason to exclude a test.
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { readFeatureFile } from '../trace/parse-feature.mjs';

const REPO = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
export const HOST_PACKAGE = 'packages/golpo_plugin_host';

/** The folders of the plugin host whose every test file is compared, less EXCLUDED: a new test joins by itself. */
export const HOST_WHOLE_DIRS = {
  'installs, updates and removal by every route': 'test/install',
  'hostile plugins, trust and network': 'test/security',
  'keys and revocation': 'test/trust',
};

/**
 * What is deliberately not compared, each with its reason; printed by every run. `hostFiles` are the test files it
 * leaves out of HOST_WHOLE_DIRS.
 */
export const EXCLUDED = [
  {
    what: 'plugin host tests that run the packaging and signing tools',
    reason: 'they start the SDK command, the fixture generator or the key rehearsal as other programs, which get no ' +
      'define of a build, and take a minute or more; what the app does with such packages is compared through ' +
      'sdk_packed_sample_test.dart, sdk_signed_sample_test.dart, signature_test.dart and vectors_test.dart',
    hostFiles: ['test/install/first_party_signing_test.dart', 'test/install/sdk_interop_test.dart', 'test/install/sdk_interop_unpacked_test.dart'],
  },
  {
    what: 'plugin host tests of a document and of the test data',
    reason: 'they check a page and that the committed hostile packages are what their generator makes: no code of the app',
    hostFiles: ['test/trust/trust_doc_test.dart', 'test/security/fixture_generation_test.dart', 'test/security/hostile_fixture_index_test.dart'],
  },
];

const excludedHostFiles = new Set(EXCLUDED.flatMap((e) => e.hostFiles ?? []));
const wholeDir = (dir) => readdirSync(join(REPO, HOST_PACKAGE, dir)).filter((f) => f.endsWith('_test.dart')).sort()
  .map((f) => `${dir}/${f}`).filter((f) => !excludedHostFiles.has(f));

/** The plugin host test files of the safety set, grouped by the spec's list. */
export const HOST_FILES = {
  'sandbox and its limits': [
    'test/native/host_value_test.dart',
    'test/native/sandbox_vectors_test.dart',
    'test/native/serializer_test.dart',
    'test/native/shim_test.dart',
    'test/native/smoke_test.dart',
    'test/native/stack_overflow_test.dart',
    'test/policy_test.dart',
    'test/runtime/bridge_test.dart',
    'test/runtime/idle_unload_test.dart',
    'test/runtime/lifecycle_test.dart',
    'test/runtime/scheduler_test.dart',
    'test/runtime/suspension_store_test.dart',
    'test/runtime/watchdog_pause_test.dart',
    'test/runtime/watchdog_test.dart',
  ],
  'capability-gated host API': [
    'test/services/fetch_test.dart',
    'test/services/host_object_test.dart',
    'test/services/host_services_directory_test.dart',
    'test/services/host_services_vectors_test.dart',
    'test/services/secure_storage_test.dart',
    'test/services/storage_test.dart',
  ],
  'spend confirmation': [
    'test/gateway/acquire_call_sites_test.dart',
    'test/gateway/acquire_test.dart',
    'test/gateway/credit_ledger_test.dart',
    'test/gateway/gateway_acquire_port_test.dart',
  ],
  ...Object.fromEntries(Object.entries(HOST_WHOLE_DIRS).map(([what, dir]) => [what, wholeDir(dir)])),
};

/** Plugin host @domain capabilities, compared whole. */
export const HOST_DOMAIN_CAPABILITIES = ['plugin-sandbox', 'plugin-host-api', 'plugin-package', 'plugin-management'];

/** The app test paths of the safety set (flutter test passes the defines to its compiler). */
export const APP_PATHS = [
  'test/features/plugins',
  'test/features/book_detail',
  'test/bdd/features/plugin-host-api',
  'test/bdd/features/plugin-management',
  'test/bdd/features/book-acquisition',
];

/**
 * What the first start does with the plugins the app ships: the store edition installs none, the open edition all but
 * Audnexus, which it offers and the store edition does not have (complete-book-details D8). Each
 * edition's run has its own job, which fails unless a test whose name matches `mustPass` ran and passed.
 */
export const FIRST_START = {
  store: { part: 'store-first-start', mustPass: /^first start of the store edition: no plugin/ },
  open: { part: 'open-first-start', mustPass: /^first start of the open edition: .*installed$/ },
};
export const FIRST_START_FILE = 'test/flavour/first_start_test.dart';

/**
 * Tests whose result is allowed to differ between the flavours: `<part>:<file> :: <full name>`, the
 * result expected in each flavour, and why. Empty: no safety test may differ (open-store-plugins design D7).
 */
export const FLAVOUR_SPECIFIC = [];

/**
 * The packages that must read no edition define. Their code is the same in both editions, so their jobs run once
 * ("run once: reads no edition"), not twice and compared. `editionReaders` finds a package that reads one again: its
 * jobs then run in both flavours at once, and test/safety-set.test.mjs fails until the read is gone or the package is
 * given its own review.
 */
export const EDITION_FREE_PACKAGES = ['packages/golpo_plugin_host', 'packages/golpo_core'];
export const EDITION_DEFINES = ['GOLPO_FLAVOUR', 'GOLPO_RELEASES_REPO', 'GOLPO_STORE_SAFE'];

/** Reading an edition define, or naming the app's flavour constants, in code (comment lines are ignored). */
const EDITION_READ = new RegExp(`(${EDITION_DEFINES.join('|')})|\\bgolpoFlavour(Define|Named)?\\b|\\bGOLPO_FLAVOUR\\b`);

function dartFiles(dir) {
  if (!existsSync(dir)) return [];
  return readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const p = join(dir, e.name);
    if (e.isDirectory()) return ['.dart_tool', 'node_modules', 'build', '.git'].includes(e.name) ? [] : dartFiles(p);
    return e.name.endsWith('.dart') ? [p] : [];
  });
}

/** The files of `pkg` (relative to repo) whose code names an edition define, with the first such line. */
export function editionReaders(repo, pkg) {
  const found = [];
  for (const file of dartFiles(join(repo, pkg))) {
    const line = readFileSync(file, 'utf8').split('\n').find((l) => !l.trimStart().startsWith('//') && EDITION_READ.test(l));
    if (line) found.push({ file: file.slice(repo.length + 1), line: line.trim() });
  }
  return found;
}

const escape = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

function featureFiles(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const p = join(dir, e.name);
    return e.isDirectory() ? featureFiles(p) : e.name.endsWith('.feature') ? [p] : [];
  });
}

/** The full test names of the compared plugin host @domain scenarios ("<Feature>: <Scenario>"). */
export function hostDomainScenarios(repo) {
  const names = [];
  for (const cap of HOST_DOMAIN_CAPABILITIES) {
    for (const file of featureFiles(join(repo, 'features', cap))) {
      const f = readFeatureFile(file);
      if (!f.tags.some((t) => t.name === 'domain')) continue;
      for (const sc of f.scenarios) names.push(`${f.name}: ${sc.name}`);
    }
  }
  return names;
}

/**
 * The jobs of one flavour's run. `part` names the group in the counts; `tool` is dart or flutter;
 * `dir` the package; `args` the test options and paths; `entry`, for a Dart job, the test files that
 * parity.mjs imports into one generated entry file so the package compiles once per flavour;
 * `onlyIn`, a flavour whose run alone has the job (not compared, must pass), with `mustPass`, the name
 * of a test that must be among the passed ones.
 */
export function safetyJobs(repo) {
  const scenarios = hostDomainScenarios(repo);
  const jobs = jobList(repo, scenarios);
  // A job whose package reads no edition define runs once, in the store run, and must pass; it is not compared.
  return jobs.map((j) => (!j.onlyIn && EDITION_FREE_PACKAGES.includes(j.dir) && editionReaders(repo, j.dir).length === 0
    ? { ...j, onlyIn: 'store', once: true, mustPass: /./ }
    : j));
}

function jobList(repo, scenarios) {
  return [
    {
      part: 'app', tool: 'flutter', dir: 'app',
      args: [
        ...(process.env.GOLPO_IN_CONTAINER === '1' ? ['--exclude-tags', 'wip || owner-run || host'] : []),
        ...APP_PATHS,
      ],
    },
    {
      part: 'plugin-host', tool: 'dart', dir: HOST_PACKAGE, entry: Object.values(HOST_FILES).flat(),
      // The files' own @Timeout does not reach a generated entry file; this is the longest of them.
      args: ['--timeout', '4m'],
    },
    {
      part: 'plugin-host-domain', tool: 'dart', dir: HOST_PACKAGE,
      args: [
        '--tags', HOST_DOMAIN_CAPABILITIES.join(' || '),
        '--name', `^domain features (${scenarios.map(escape).join('|')})$`,
        'test/bdd/domain_features_test.dart',
      ],
      expected: scenarios.length,
    },
    {
      part: 'core-acquisition', tool: 'dart', dir: 'packages/golpo_core',
      args: ['--tags', 'book-acquisition', 'test/bdd/domain_features_test.dart'],
    },
    ...Object.entries(FIRST_START).map(([onlyIn, { part, mustPass }]) => ({
      part, tool: 'flutter', dir: 'app', onlyIn, mustPass, args: [FIRST_START_FILE],
    })),
  ];
}

/** One line per part, for the printed summary. */
export const PART_DESCRIPTIONS = {
  app: `app ${APP_PATHS.join(', ')} (the plugin screens: add, consent with the unverified warning, updates, ` +
    'permission diff, sign-in, spend confirmation; and the @widget host API, plugin management and acquisition scenarios)',
  'plugin-host': Object.entries(HOST_FILES).map(([k, v]) => `${k}: ${v.length} files`).join('; ') +
    ` (${HOST_PACKAGE}, one generated entry file)`,
  'plugin-host-domain': `every plugin host @domain scenario of ${HOST_DOMAIN_CAPABILITIES.join(', ')}`,
  'core-acquisition': 'golpo_core @domain book-acquisition scenarios (host-owned confirmation before spending, ' +
    'confirmation cannot be skipped, single-use token)',
  'store-first-start': `store only, not compared: app ${FIRST_START_FILE} (the first start installs no plugin)`,
  'open-first-start': `open only, not compared: app ${FIRST_START_FILE} (the first start installs the plugins the app ships)`,
};
