// Which builds does a change need? (`make build-check`, bootstrap-foundation 7.4.)
//
// The list below names what is SAFE TO SKIP, not what must be built: a path that no rule matches is built for
// both platforms, so a new folder nobody classified costs a build, never a missed one. The first matching rule
// wins. `android` and `ios` say whether a change to the path can reach that app. A test
// (test/classify.test.mjs) fails for a new top-level entry, or a new entry of `app/` or `tools/`, that has no
// rule, so the list is looked at whenever the layout changes.
//
// What reaches an app: everything of `app/` except its tests and notes, `app/android` only the Android app,
// `app/ios` only the iPhone app, every package (but the plugin SDK, a Node package), pubspec files, the
// pinned versions, the Makefile and the scripts that build. What does not: documentation, plan text,
// feature files, the plugin sources (a plugin reaches the app only as the committed bundle in
// `app/assets/plugins`, which is an app path), tests, and the tooling that checks, audits or documents.

const BOTH = { android: true, ios: true };
const ANDROID = { android: true, ios: false };
const IOS = { android: false, ios: true };
const NONE = { android: false, ios: false };

/** [pattern, effect, what it is]. Order matters: first match wins. */
export const RULES = Object.freeze([
  // the app
  [/^app\/assets\//, BOTH, 'app assets'],
  [/^app\/android\/app\/src\/(test|testOpen|androidTest)\//, NONE, 'Android unit tests'],
  [/^app\/android\//, ANDROID, 'the Android project'],
  [/^app\/ios\/RunnerTests\//, NONE, 'iOS unit tests'],
  [/^app\/ios\//, IOS, 'the iOS project'],
  [/^app\/(test|integration_test)\//, NONE, 'app tests'],
  [/^app\/(README\.md|analysis_options\.yaml|dart_test\.yaml|\.gitignore|\.metadata)$/, NONE, 'app notes and lint settings'],
  [/^app\//, BOTH, 'the app'],
  // packages
  [/^packages\/plugin_sdk\//, NONE, 'the plugin SDK (a Node package; plugins reach the app as the committed bundle)'],
  [/^packages\/[^/]+\/(test\/|[^/]*\.md$)/, NONE, 'package tests and notes'],
  [/^packages\//, BOTH, 'a package'],
  // plugins: their bundle is an app path
  [/^plugins\//, NONE, 'plugin sources (the bundle in app/assets/plugins is an app path)'],
  // tooling: tests of any tool first
  [/^tools\/[^/]+\/test\//, NONE, 'tests of a tool'],
  [/^tools\/android\//, ANDROID, 'Android build scripts'],
  [/^tools\/ios\//, IOS, 'iOS build scripts'],
  [/^tools\/(lib|quickjs|psl)\//, BOTH, 'shared build scripts and native sources'],
  [/^tools\/(versions\.env|bundle-plugins\.sh)$/, BOTH, 'pinned versions and the plugin bundler'],
  [
    /^tools\/(analyze\.sh|audit|bdd|bench|board|brand|build-check|check\.sh|check-docs|ci|container|cucumber\.cjs|coverage|docs-check|doctor|e2e-android|e2e-ios|fake-range-server|flavour-parity|format\.sh|fuzz|guardrails|hooks|landing-shots\.sh|mock-store|package-lock\.json|package\.json|plugin-fixtures|plugin-fixtures\.sh|push-report|record-fixtures|release|run\.sh|setup\.sh|test|test-watch|test\.sh|trace)(\/|$)/,
    NONE,
    'tooling that checks, documents or releases',
  ],
  // the repository root
  [/^(Makefile|pubspec\.yaml|pubspec\.lock|\.fvmrc|\.tool-versions)$/, BOTH, 'the root build files'],
  [
    /^(docs|openspec|features|\.agents|\.claude|\.github)\/|^(AGENTS\.md|README\.md|CHANGELOG\.md|LICENSE|golpo\.board\.md|CODEOWNERS|Containerfile|\.containerignore|\.editorconfig|\.gitignore|\.gitleaks\.toml|\.mcp\.json|analysis_options\.yaml|lefthook\.yml)$/,
    NONE,
    'documentation (the CHANGELOG.md of `make release-bump` too), plan text, features, repository settings',
  ],
]);

/** The rule of one path: { effect, what, rule } with rule null when nothing matched (built for both). */
export function classifyPath(path) {
  for (const [pattern, effect, what] of RULES) if (pattern.test(path)) return { ...effect, what, rule: pattern };
  return { ...BOTH, what: 'not classified: built to be safe', rule: null };
}

/**
 * Decides from a list of changed paths. `android` and `ios` hold the paths that make the build necessary
 * (at most `limit` shown by callers); `none` the paths that need no build; `unclassified` those no rule knows.
 */
export function decide(paths) {
  const out = { android: [], ios: [], none: [], unclassified: [] };
  for (const path of paths) {
    const c = classifyPath(path);
    if (c.rule === null) out.unclassified.push(path);
    if (c.android) out.android.push(path);
    if (c.ios) out.ios.push(path);
    if (!c.android && !c.ios) out.none.push(path);
  }
  return out;
}
