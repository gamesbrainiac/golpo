/// Step definitions for the `plugin-sandbox` feature files (task PLG-201),
/// run by the plugin host package's domain suite (`domainSuiteOf` in
/// `golpo_bdd`).
///
/// Every phrase is a stub that throws [UnimplementedError] until task PLG-216
/// ("Turn the @plugin-sandbox step definitions green") replaces it, so a
/// scenario that loses its `@wip` tag early fails loudly instead of reporting
/// "undefined". The hostile fixtures the steps name live in
/// `test/fixtures/hostile/` (see its `index.json`).
library;

import 'package:golpo_bdd/golpo_bdd.dart';

/// Every step phrase used by `features/plugin-sandbox/`, with `{string}` and
/// `{int}` marking parameters. Keywords (Given/When/Then) are not part of a
/// match.
const _pluginSandboxSteps = <String>[
  // Setup.
  'a plugin that runs the hostile fixture {string}',
  'another plugin that runs the hostile fixture {string}',
  'plugin {string} runs the hostile fixture {string}',
  'a plugin that has written log entries',
  'audio is playing',
  'the plugin declares capability {string}',
  'the plugin is loaded',
  'the plugin may fetch from an allowlisted domain that serves JavaScript text',
  'the plugin\'s secure storage holds the access token {string}',
  'the host fetch never responds',
  'the host fetch takes {int} seconds to respond',
  // Actions.
  'the host calls {string} on the plugin',
  'the host calls {string} on the plugin and the call consumes its full CPU budget',
  'plugin {string} is called at {string} and then plugin {string} is called at {string}',
  'the plugin is loaded',
  'the call times out',
  'the call opens a sign-in sheet',
  'the user takes {int} minutes to sign in, including a two-factor code',
  'the caller cancels the call',
  '{int} calls are made to the plugin while its first call is still running',
  'plugin {string} is mid-way through a {int} second call',
  'plugin {string} receives a {string} call',
  'the plugin receives no call for {int} minutes',
  'the plugin faults on {int} calls within {int} minutes',
  'a screen reader user opens the plugin log',
  // Outcomes.
  'plugin {string} observes undefined for {string}',
  'objects in plugin {string} and its host-provided results have no {string} property',
  'the reachable globals and host objects match the allowlist snapshot',
  'none of them addresses another plugin or the library',
  'every attempt throws a reference or type error',
  'no file is read',
  'the identifiers {string} and {string} are undefined',
  'the global {string} is not an ambient network primitive',
  'no network connection is opened',
  'module loading is unavailable',
  'the attempt throws',
  'the evaluated code sees the same globals as the plugin',
  'the attempt to reach host internals fails',
  'the call fails with plugin-fault reason {string}',
  'the call fails with plugin-fault reason {string} within {int} seconds',
  'the call fails with plugin-fault reason {string} after {int} seconds',
  'the app UI remains responsive',
  'the call succeeds',
  'the call is not timed out',
  'the deadline is paused while the host sheet waits for the user',
  'the CPU time used is below the CPU budget',
  'the host aborts that request',
  'the response is discarded',
  'the app process is still running',
  'no native stack overflow occurs',
  'no results are delivered from it',
  'host memory use stays below {int} MB',
  'the plugin\'s getter is not invoked by the host',
  'playback continues without gaps',
  'the Now Playing controls still respond',
  'the app keeps rendering throughout',
  'the app accepts taps throughout',
  'the other plugin\'s calls still succeed',
  'the host suspends the plugin',
  'the host stops routing calls to it',
  'the plugin list shows it as {string}',
  'loading fails with plugin-fault reason {string} naming {string}',
  'loading fails with plugin-fault reason {string}',
  'the plugin is marked as failed to load',
  'its runtime is disposed and its memory released',
  'the next call reloads it',
  '{int} of them are queued',
  'the 6th fails immediately with {string}',
  'plugin {string} starts its call without waiting for plugin {string}',
  'the call ends as cancelled',
  'its pending fetches are aborted',
  'any late result is discarded',
  'the plugin\'s log shows {string} with level {string}, the call id and entry point {string}',
  'only the most recent {int} log entries are retained',
  'the storage used for logs does not grow further',
  'each entry is announced with its level, time and message',
  'the text respects the system text scale',
  'the stored log entry shows {string} in place of the token',
  'the log entry for the fetch shows the URL and status',
  'the {string} header value is shown as {string}',
];

/// Registers the plugin-sandbox steps, all failing stubs for now.
void registerPluginSandboxSteps(StepRegistry registry) {
  for (final step in _pluginSandboxSteps.toSet()) {
    registry.define(step, (ctx, args) {
      throw UnimplementedError(step);
    });
  }
}
