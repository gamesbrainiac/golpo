// The safety set of the flavour parity run (add-open-distribution task 1.9, OPN-109; build-flavours
// spec, "Safety behaviour is identical in both flavours"). Owner decision (2026-12-25): parity covers
// what both flavours have: the plugin sandbox and its limits, the capability-gated host API, the
// permission and consent model for the plugins both can install (the bundled first-party plugins) and
// the host-owned spend confirmation, through install routes both flavours share. The file, link, QR,
// repository and manifest-link routes and the unverified warning they lead to exist only in the open
// flavour and are tested there by the normal suites; the store run proves the routes are absent.
//
// parity.mjs runs every compared job once per flavour, one process at a time. Widen the set freely;
// narrowing it, or adding to EXCLUDED or FLAVOUR_SPECIFIC, needs review.
import { readdirSync } from 'node:fs';
import { join } from 'node:path';
import { readFeatureFile } from '../trace/parse-feature.mjs';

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
    'test/security/network_policy_test.dart',
    'test/security/resource_abuse_test.dart',
    'test/security/sandbox_escape_test.dart',
    'test/security/storage_isolation_test.dart',
  ],
  'capability-gated host API': [
    'test/security/contract_abuse_test.dart',
    'test/services/fetch_test.dart',
    'test/services/host_object_test.dart',
    'test/services/host_services_directory_test.dart',
    'test/services/host_services_vectors_test.dart',
    'test/services/secure_storage_test.dart',
    'test/services/storage_test.dart',
  ],
  'permissions and consent for bundled plugins': [
    'test/install/bundled_route_management_test.dart',
    'test/install/bundled_seeding_test.dart',
    'test/install/bundled_test.dart',
    'test/install/signature_test.dart',
    'test/install/texts_consent_summary_test.dart',
    'test/security/bundled_route_trust_test.dart',
  ],
  'spend confirmation': [
    'test/gateway/acquire_call_sites_test.dart',
    'test/gateway/acquire_test.dart',
    'test/gateway/credit_ledger_test.dart',
    'test/gateway/gateway_acquire_port_test.dart',
  ],
};

/** Plugin host @domain capabilities compared whole, and the plugin-management features compared. */
const HOST_DOMAIN_CAPABILITIES = ['plugin-sandbox', 'plugin-host-api', 'plugin-package'];
const HOST_DOMAIN_MANAGEMENT_FEATURES = ['Bundled first-party plugins'];

/** The app test paths of the safety set (flutter test passes the defines to its compiler). */
export const APP_PATHS = [
  'test/features/plugins/account_warning_test.dart',
  'test/features/plugins/confirm',
  'test/features/plugins/consent_secret_settings_test.dart',
  'test/features/plugins/consent_sheet_test.dart',
  'test/features/plugins/credit_alert_test.dart',
  'test/features/plugins/host',
  'test/features/plugins/permission_diff_test.dart',
  'test/features/plugins/sign_in',
  'test/features/book_detail',
  'test/bdd/features/plugin-host-api',
  'test/bdd/features/book-acquisition',
  'test/bdd/features/plugin-management/consent_test.dart',
];

/** The bundled-route versions (task 1.18) of the file-route safety tests, compared above. */
const BUNDLED_MANAGEMENT = 'packages/golpo_plugin_host/test/install/bundled_route_management_test.dart';
const BUNDLED_TRUST = 'packages/golpo_plugin_host/test/security/bundled_route_trust_test.dart';

/**
 * What is deliberately not compared, each with its reason; printed by every run. `kind` says how it
 * is left out: a whole file or directory, or the tests or scenarios whose name matches `match`.
 * `bundledVersion` names the compared file that proves, through the bundled route both flavours
 * share (task 1.18, OPN-118), the properties of an entry that also exist in a store build; what the
 * entry proves beyond that needs a route the store flavour removes and stays open-only.
 */
export const EXCLUDED = [
  {
    what: 'packages/golpo_plugin_host/test/install/safe_mode_test.dart',
    reason: 'the store-safe guard: asserts the install-route difference itself and names the flavour in ' +
      'its test names; run in the store flavour as the "routes absent" check below, and by tools/test.sh',
  },
  {
    what: 'packages/golpo_plugin_host/test/install/{installer,update}_test.dart',
    reason: 'install and update consent, conflicts and recovery, all installed from a package file: ' +
      'the file route is absent in store (SourceNotAllowed). Open-only beyond the bundled versions: the ' +
      'unverified and unsigned trust levels, rotation statements, link update checks, stage-by-stage ' +
      'cancellation, crash recovery and races of file installs',
    bundledVersion: [BUNDLED_MANAGEMENT, BUNDLED_TRUST],
  },
  {
    what: 'packages/golpo_plugin_host/test/security/trust_pipeline_test.dart',
    reason: 'signature, revocation and rollback checks driven through file installs (SourceNotAllowed in store). ' +
      'Open-only beyond the bundled version: revocation by a third-party signing key, rotation statements, ' +
      'permission escalation through link updates, and the store-safe declines of shared files and links',
    bundledVersion: [BUNDLED_TRUST],
  },
  {
    what: 'packages/golpo_plugin_host/test/trust/trust_store_test.dart',
    reason: 'its "store-safe mode allows only first-party" test asks isTrustAllowed(unverified, ' +
      'storeSafe: false) to be true, which a store build refuses by design (a caller can only tighten)',
  },
  {
    what: 'packages/golpo_plugin_host/test/install/{package_fetch,manifest_link_fetch,manifest_file_source,' +
      'repo_resolver,repo_resolver_manifest,link_updates,manifest_link_updates,unpacked_source,' +
      'unpacked_validation,signature_fetch,update_source}_test.dart and security/{link_update_security,' +
      'unpacked_form,same_id_install}_test.dart',
    reason: 'the link, repository, manifest-link, manifest-file and unpacked routes: open flavour only',
  },
  {
    what: '@domain plugin-management features other than "Bundled first-party plugins"',
    reason: 'install sources and consent, trust levels, revocation, removal, enable and disable, updates, ' +
      'same-id install, API version, link and repository installs: every scenario installs its plugin ' +
      'from a file, link or repository (SourceNotAllowed or the step fails in store). Their bundled ' +
      'versions: enable and disable, removal, API version, invalid package, cancel, same-id and updates ' +
      '(management file), revocation and removal through the host (trust file). Open-only: trust levels ' +
      '(the unknown-key badge), link and repository installs, non-HTTPS links',
    bundledVersion: [BUNDLED_MANAGEMENT, BUNDLED_TRUST],
  },
  {
    what: '@domain plugin-package "Unpacked package form"',
    reason: 'the unpacked form is an open-only install route (compiled out in store)',
  },
  {
    what: '@domain plugin-package "Publisher signature and canonical manifest form: Missing signature"',
    reason: 'asserts the package can be installed as unverified, which store refuses by design',
  },
  {
    what: 'app test/features/plugins/{add_plugin,install_sources,manifest_file_install,manifest_link_install,' +
      'repo_install,link_update_ui,a11y}_test.dart and @widget plugin-management add-plugin, manifest_link_ui',
    reason: 'the Add plugin screen and its install controls: open flavour only (the a11y goldens show them)',
  },
  ...[
    'restore built-in plugins never resets or downgrades an installed plugin',
    'newer and older bundled versions a newer sideloaded version is never downgraded by an older bundled one',
  ].map((name) => ({
    what: `packages/golpo_plugin_host/test/install/bundled_test.dart "${name}"`,
    reason: 'sets up a newer version installed by hand from a package file (PackageBytesSource), a route the ' +
      'store flavour lacks, so in store it fails at the install; the store has no hand-installed plugin to protect',
    hostNameExcluded: `test/install/bundled_test.dart ${name}`,
  })),
  {
    what: 'app consent_sheet_test.dart group "install from the file picker through the real host"',
    reason: 'opens the consent sheet through the file picker route (SourceNotAllowed(file) in store). Open-only: ' +
      'a store build shows no install consent sheet through the real host (a bundled plugin installs without ' +
      'one and the app declines a bundled update that needs approval, held as the trust file proves); the ' +
      'sheet itself over a first-party request is compared in the other groups of this file',
    appNameExcluded: 'install from the file picker through the real host ',
  },
];

/**
 * Tests whose result is allowed to differ between the flavours: `<part>:<file> :: <full name>`, the
 * result expected in each flavour, and why. Only open-only install paths may appear here.
 */
export const FLAVOUR_SPECIFIC = [];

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
  const caps = [...HOST_DOMAIN_CAPABILITIES, 'plugin-management'];
  for (const cap of caps) {
    for (const file of featureFiles(join(repo, 'features', cap))) {
      const f = readFeatureFile(file);
      if (!f.tags.some((t) => t.name === 'domain')) continue;
      if (cap === 'plugin-management' && !HOST_DOMAIN_MANAGEMENT_FEATURES.includes(f.name)) continue;
      if (f.name === 'Unpacked package form') continue;
      for (const sc of f.scenarios) {
        if (f.name === 'Publisher signature and canonical manifest form' && sc.name === 'Missing signature') continue;
        names.push(`${f.name}: ${sc.name}`);
      }
    }
  }
  return names;
}

/**
 * The jobs of one flavour's run. `part` names the group in the counts; `tool` is dart or flutter;
 * `dir` the package; `args` the test options and paths; `entry`, for a Dart job, the test files that
 * parity.mjs imports into one generated entry file so the package compiles once per flavour;
 * `onlyIn`, a flavour whose run alone has the job (not compared, must pass).
 */
export function safetyJobs(repo) {
  const scenarios = hostDomainScenarios(repo);
  const hostExcluded = EXCLUDED.filter((e) => e.hostNameExcluded).map((e) => escape(e.hostNameExcluded));
  const appExcluded = EXCLUDED.filter((e) => e.appNameExcluded).map((e) => escape(e.appNameExcluded));
  return [
    {
      part: 'app', tool: 'flutter', dir: 'app',
      args: [
        ...(process.env.GOLPO_IN_CONTAINER === '1' ? ['--exclude-tags', 'wip || owner-run || host'] : []),
        '--name', `^(?!(${appExcluded.join('|')}))`,
        ...APP_PATHS,
      ],
    },
    {
      part: 'plugin-host', tool: 'dart', dir: 'packages/golpo_plugin_host', entry: Object.values(HOST_FILES).flat(),
      args: ['--name', `^(?!(${hostExcluded.join('|')})$)`],
    },
    {
      part: 'plugin-host-domain', tool: 'dart', dir: 'packages/golpo_plugin_host',
      args: [
        '--tags', [...HOST_DOMAIN_CAPABILITIES, 'plugin-management'].join(' || '),
        '--name', `^domain features (${scenarios.map(escape).join('|')})$`,
        'test/bdd/domain_features_test.dart',
      ],
      expected: scenarios.length,
    },
    {
      part: 'core-acquisition', tool: 'dart', dir: 'packages/golpo_core',
      args: ['--tags', 'book-acquisition', 'test/bdd/domain_features_test.dart'],
    },
    {
      part: 'store-routes-absent', tool: 'dart', dir: 'packages/golpo_plugin_host', onlyIn: 'store',
      args: ['test/install/safe_mode_test.dart'],
    },
  ];
}

/** One line per part, for the printed summary. */
export const PART_DESCRIPTIONS = {
  app: `app ${APP_PATHS.join(', ')} (consent sheet, permission diff, sign-in sheet and warning, spend ` +
    'confirmation sheet, credit alert, confirm flow, and the @widget host API, acquisition and consent scenarios)',
  'plugin-host': Object.entries(HOST_FILES).map(([k, v]) => `${k}: ${v.length} files`).join('; ') +
    ' (packages/golpo_plugin_host, one generated entry file)',
  'plugin-host-domain': `plugin host @domain scenarios of ${HOST_DOMAIN_CAPABILITIES.join(', ')} and the ` +
    `plugin-management features ${HOST_DOMAIN_MANAGEMENT_FEATURES.map((f) => `"${f}"`).join(', ')}`,
  'core-acquisition': 'golpo_core @domain book-acquisition scenarios (host-owned confirmation before spending, ' +
    'confirmation cannot be skipped, single-use token)',
  'store-routes-absent': 'store flavour only, not compared: packages/golpo_plugin_host safe_mode_test.dart ' +
    'with the real store defines (only the bundled route is allowed; link, repository, manifest-link, ' +
    'file and unpacked routes are refused or compiled out)',
};
