/// Step definitions for the `plugin-sandbox` feature files (task PLG-201),
/// run by the plugin host package's domain suite (`domainSuiteOf` in
/// `golpo_bdd`).
///
/// Every phrase is a stub that throws [UnimplementedError] until task PLG-216
/// ("Turn the @plugin-sandbox step definitions green") replaces it, so a
/// scenario that loses its `@wip` tag early fails loudly instead of reporting
/// "undefined". The steps of "Time waiting for the user is not counted"
/// (task PLG-421) are real: see [_registerUserWaitSteps]; "the host calls
/// {string} on the plugin" among them is generic (it calls the entry point
/// on the scenario's plugin, `scenarioPlugin` of `host_object_steps.dart`). The hostile fixtures the steps name live in
/// `test/fixtures/hostile/` (see its `index.json`).
library;

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../runtime/watchdog_test.dart' show FakeClock;
import 'host_object_steps.dart';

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
  'the plugin may fetch from an allowlisted domain that serves JavaScript text',
  'the plugin\'s secure storage holds the access token {string}',
  'the host fetch never responds',
  'the host fetch takes {int} seconds to respond',
  // Actions.
  'the host calls {string} on the plugin and the call consumes its full CPU budget',
  'plugin {string} is called at {string} and then plugin {string} is called at {string}',
  'the call times out',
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

/// Registers the plugin-sandbox steps: failing stubs, and the real steps
/// of [_registerUserWaitSteps].
void registerPluginSandboxSteps(StepRegistry registry) {
  for (final step in _pluginSandboxSteps.toSet()) {
    registry.define(step, (ctx, args) {
      throw UnimplementedError(step);
    });
  }
  _registerUserWaitSteps(registry);
}

void _expect(bool ok, String message) {
  if (!ok) throw StateError(message);
}

/// What the deadline looked like during the user's wait.
typedef _Seen = ({bool paused, bool expired, Duration remaining});

/// "Time waiting for the user is not counted" (task PLG-421): a real
/// `signIn` call in the QuickJS sandbox opens a sheet through the real
/// sign-in service; the scenario's fake clock stands in for the minutes.
void _registerUserWaitSteps(StepRegistry registry) {
  registry
    ..define('the host calls {string} on the plugin', (ctx, args) async {
      final runtime = await scenarioPlugin(ctx);
      ctx['call'] = runtime
          .call(args[0]! as String, const [])
          .then<Object?>((v) => v, onError: (Object e) => e);
    })
    ..define('the call opens a sign-in sheet', (ctx, args) async {
      final presenter = ctx['signInPresenter']! as ScenarioSignInPresenter;
      final sheet = await presenter.waitForSheet();
      _expect(
        sheet.startUrl.host == 'accounts.example.org',
        'Unexpected sheet $sheet',
      );
      final request = scenarioHostRequests(ctx).last;
      final runtime = ctx['runtime']! as PluginRuntime;
      final deadline = runtime.deadlineOf(request.callId);
      _expect(deadline != null, 'The call has no running deadline');
      ctx['deadline'] = deadline;
      ctx['deadlineAtOpen'] = deadline!.remaining;
    })
    ..define(
      'the user takes {int} minutes to sign in, including a two-factor code',
      (ctx, args) async {
        final clock = ctx['clock']! as FakeClock;
        final deadline = ctx['deadline']! as DeadlineStatus;
        final minutes = args[0]! as int;
        final seen = <_Seen>[];
        for (var i = 0; i < minutes; i++) {
          clock.advance(const Duration(minutes: 1));
          await Future<void>.delayed(Duration.zero);
          seen.add((
            paused: deadline.isPaused,
            expired: deadline.hasExpired,
            remaining: deadline.remaining,
          ));
        }
        ctx['seen'] = seen;
        ctx['waited'] = Duration(minutes: minutes);
        // The store sends the user back with a code after the second
        // factor.
        (ctx['signInPresenter']! as ScenarioSignInPresenter).complete(
          'golpo-open-plugin://callback/org.example.hostobject?code=2fa-ok',
        );
      },
    )
    ..define('the call is not timed out', (ctx, args) async {
      final result = await (ctx['call']! as Future<Object?>);
      _expect(
        result is Map &&
            result['callbackUrl'] ==
                'golpo-open-plugin://callback/org.example.hostobject'
                    '?code=2fa-ok',
        'The call did not complete with the callback: $result',
      );
    })
    ..define('the deadline is paused while the host sheet waits for the user', (
      ctx,
      args,
    ) {
      final waited = ctx['waited']! as Duration;
      final limit = pluginCallDeadlineFor('signIn');
      _expect(
        waited > limit,
        'The wait ($waited) must outlast the deadline ($limit)',
      );
      final atOpen = ctx['deadlineAtOpen']! as Duration;
      final seen = ctx['seen']! as List<_Seen>;
      _expect(seen.isNotEmpty, 'Nothing was observed');
      for (final s in seen) {
        _expect(s.paused, 'The deadline ran while the sheet was open');
        _expect(!s.expired, 'The deadline expired while the user waited');
        _expect(
          s.remaining == atOpen,
          'Time was counted: ${s.remaining} left of $atOpen',
        );
      }
    });
}
