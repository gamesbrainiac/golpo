/// Step definitions for the `plugin-sandbox` feature files (tasks PLG-201,
/// PLG-421 and PLG-216), run by the plugin host package's domain suite
/// (`domainSuiteOf` in `golpo_bdd`).
///
/// The scenarios run hostile fixture plugins (`test/fixtures/hostile/`, see
/// its `index.json`) through the real scheduler, runtime and worker isolates,
/// the real log store and the real secure storage service: see [SandboxLab]
/// (`test/support/sandbox_lab.dart`). Time is simulated on the lab's fake
/// clock; limits that a real CPU or heap would take seconds to reach are the
/// reduced ones the unit tests use, and the spec's own values are asserted
/// from `policy.dart`.
///
/// "the plugin is loaded" (`host_object_steps.dart`) and "the host calls
/// {string} on the plugin" are generic: in a scenario that named a hostile
/// fixture they act on its plugin through the lab, otherwise on the host
/// object scenarios' plugin ([_registerUserWaitSteps], task PLG-421).
///
/// Left as failing stubs, because they belong to the device-only scenarios
/// of task PLG-214 (real audio and rendering): see [_deviceSteps].
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/vectors.dart'
    show sandboxForbiddenGlobals, sandboxGlobals;
import 'package:test/test.dart';

import '../runtime/watchdog_test.dart' show FakeClock;
import '../support/sandbox_lab.dart';
import 'host_object_steps.dart';

/// Step phrases of the device-only scenarios (task PLG-214): real audio and
/// rendering cannot run in a host dart test.
const _deviceSteps = <String>[
  'audio is playing',
  'the host calls {string} on the plugin and the call consumes its full CPU budget',
  'playback continues without gaps',
  'the Now Playing controls still respond',
  'the app keeps rendering throughout',
  'the app accepts taps throughout',
];

/// Registers the plugin-sandbox steps.
void registerPluginSandboxSteps(StepRegistry registry) {
  for (final step in _deviceSteps) {
    registry.define(step, (ctx, args) {
      throw UnimplementedError(step);
    });
  }
  _registerSetupSteps(registry);
  _registerCallSteps(registry);
  _registerIsolationSteps(registry);
  _registerAmbientSteps(registry);
  _registerFaultSteps(registry);
  _registerLifecycleSteps(registry);
  _registerLogSteps(registry);
  _registerUserWaitSteps(registry);
}

void _expect(bool ok, String message) {
  if (!ok) throw StateError(message);
}

// ---------------------------------------------------------------------------
// The scenario's world.

Future<SandboxLab> _lab(ScenarioContext ctx) async {
  final existing = ctx['sandbox.lab'];
  if (existing is SandboxLab) return existing;
  final lab = await SandboxLab.create();
  ctx['sandbox.lab'] = lab;
  // "the plugin is loaded" (host_object_steps.dart) calls this: the
  // scheduler loads a runtime for its first call, so the plugin's load is
  // driven by one call of its `search`, whose outcome (a value or the load
  // fault) is kept for the Then steps.
  ctx['sandbox.load'] = () async {
    ctx['sandbox.loaded'] = await lab.run('plugin', 'search');
    // The scheduler arms its idle countdown when the call's turn is over.
    await pumpEventQueue();
  };
  return lab;
}

SandboxLab? _labOrNull(ScenarioContext ctx) {
  final lab = ctx['sandbox.lab'];
  return lab is SandboxLab ? lab : null;
}

/// What a scenario's main call did to the event loop and memory.
final class _Watch {
  _Watch(this.rssBefore);

  final int rssBefore;
  var turnsWhilePending = 0;
}

LabCall _call(ScenarioContext ctx) => ctx['sandbox.call']! as LabCall;

/// The scenario's main call, started for the first Then step.
void _startMainCall(ScenarioContext ctx, SandboxLab lab, String entryPoint) {
  final call = lab.start('plugin', entryPoint);
  ctx['sandbox.call'] = call;
  final watch = _Watch(ProcessInfo.currentRss);
  ctx['sandbox.watch'] = watch;
  // The main isolate keeps turning while the plugin runs in its worker.
  unawaited(() async {
    while (!call.done && watch.turnsWhilePending < 1000) {
      await Future<void>.delayed(Duration.zero);
      if (!call.done) watch.turnsWhilePending++;
    }
  }());
}

/// The scenario's main call failed with `plugin-fault` [reason].
Future<PluginFault> _fault(ScenarioContext ctx, String reason) async {
  final outcome = await _call(ctx).result;
  _expect(
    outcome is PluginFault && outcome.reason.wireName == reason,
    'Expected plugin-fault $reason, the call ended with $outcome',
  );
  return outcome! as PluginFault;
}

Future<Map<String, Object?>> _valueOf(ScenarioContext ctx) async {
  final outcome = await _call(ctx).result;
  _expect(outcome is Map, 'The call did not return a result: $outcome');
  return (outcome! as Map).cast<String, Object?>();
}

/// The text of an app source file (the repository root is found from the
/// working directory).
String _appSource(String relative) {
  var dir = Directory.current.absolute;
  while (true) {
    final file = File('${dir.path}/app/lib/$relative');
    if (file.existsSync()) return file.readAsStringSync();
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('app/lib/$relative missing');
    dir = parent;
  }
}

// ---------------------------------------------------------------------------
// Setup.

void _registerSetupSteps(StepRegistry registry) {
  registry
    ..define('a plugin that runs the hostile fixture {string}', (
      ctx,
      args,
    ) async {
      (await _lab(ctx)).add('plugin', args[0]! as String);
    })
    ..define('another plugin that runs the hostile fixture {string}', (
      ctx,
      args,
    ) async {
      (await _lab(ctx)).add('other', args[0]! as String);
    })
    ..define('plugin {string} runs the hostile fixture {string}', (
      ctx,
      args,
    ) async {
      (await _lab(ctx)).add(args[0]! as String, args[1]! as String);
    })
    ..define('the plugin declares capability {string}', (ctx, args) async {
      final lab = await _lab(ctx);
      final capability = PluginCapability.fromWireName(args[0]! as String);
      _expect(capability != null, 'unknown capability ${args[0]}');
      lab.spec('plugin').capabilities.add(capability!);
    })
    ..define('the plugin may fetch from an allowlisted domain that serves '
        'JavaScript text', (ctx, args) async {
      final lab = await _lab(ctx);
      lab.dispatcher
        ..modes[lab.spec('plugin').id] = FetchMode.served
        ..servedBody = 'globalThis.hit = 1; export default 1;';
    })
    ..define('the plugin\'s secure storage holds the access token {string}', (
      ctx,
      args,
    ) async {
      final lab = await _lab(ctx);
      final spec = lab.spec('plugin')..secureStorage = true;
      await lab.secure.set(spec.id, 'accessToken', args[0]);
    })
    ..define('the host fetch never responds', (ctx, args) async {
      final lab = await _lab(ctx);
      lab.dispatcher.modes[lab.spec('plugin').id] = FetchMode.held;
    })
    ..define('the host fetch takes {int} seconds to respond', (
      ctx,
      args,
    ) async {
      (await _lab(ctx)).simulateSlowFetch('plugin', args[0]! as int);
    });
}

// ---------------------------------------------------------------------------
// Calls and their outcomes.

void _registerCallSteps(StepRegistry registry) {
  registry
    ..define('the host calls {string} on the plugin', (ctx, args) async {
      final lab = _labOrNull(ctx);
      if (lab == null) {
        // The host object scenarios' plugin (PLG-421).
        final runtime = await scenarioPlugin(ctx);
        ctx['call'] = runtime
            .call(args[0]! as String, const [])
            .then<Object?>((v) => v, onError: (Object e) => e);
        return;
      }
      await lab.ensure();
      _startMainCall(ctx, lab, args[0]! as String);
    })
    ..define('the call fails with plugin-fault reason {string}', (
      ctx,
      args,
    ) async {
      // A host service call made by a step (no sandbox lab call): its
      // refusal is the scenario's `call.error` (DBR-104).
      final error = ctx['call.error'];
      if (ctx['sandbox.call'] == null && error is HostCallError) {
        _expect(
          error.code == 'plugin-fault' && error.reason == args[0],
          'Expected plugin-fault ${args[0]}, the call failed with $error',
        );
        return;
      }
      await _fault(ctx, args[0]! as String);
    })
    ..define('the call fails with plugin-fault reason {string} within {int} '
        'seconds', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      final fault = await _fault(ctx, args[0]! as String);
      final seconds = Duration(seconds: args[1]! as int);
      // The interrupt is the CPU budget of the shim (thread CPU time), which
      // is below the bound, and no wall-clock deadline was needed.
      _expect(
        fault.reason == PluginFaultReason.cpuLimit && pluginCpuBudget < seconds,
        'The CPU budget $pluginCpuBudget is not below $seconds',
      );
      _expect(
        lab.clock.now == Duration.zero,
        'The call needed a deadline (${lab.clock.now} passed)',
      );
      _expect(
        lab.observer('plugin').faults.single.runtimeDiscarded,
        'The runaway runtime was not discarded',
      );
    })
    ..define('the call fails with plugin-fault reason {string} after {int} '
        'seconds', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      final fault = await _fault(ctx, args[0]! as String);
      final limit = Duration(seconds: args[1]! as int);
      // The deadline of the entry point is the spec's; the runtime also
      // ends a call early when nothing can ever settle its promise, so the
      // fake clock may not have moved at all, but never past the deadline.
      final entry = _call(ctx).entryPoint;
      _expect(
        pluginCallDeadlineFor(entry) == limit,
        'The deadline of $entry is ${pluginCallDeadlineFor(entry)}, not '
        '$limit',
      );
      _expect(
        lab.clock.now <= limit && fault.reason == PluginFaultReason.timeout,
        'Timed out after ${lab.clock.now}',
      );
    })
    ..define('the app UI remains responsive', (ctx, args) async {
      await _call(ctx).result;
      final watch = ctx['sandbox.watch']! as _Watch;
      _expect(
        watch.turnsWhilePending >= 1,
        'The main isolate ran no event while the plugin was running',
      );
    })
    ..define('the call succeeds', (ctx, args) async {
      final outcome = await _call(ctx).result;
      _expect(
        outcome is Map,
        'The call did not succeed, it ended with $outcome',
      );
    })
    ..define('the CPU time used is below the CPU budget', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      // The CPU budget of this scenario is below the real time the host
      // fetch took, and nothing was charged for the wait: the call
      // succeeded (a charge would have faulted it with cpu-limit).
      _expect(
        lab.observer('plugin').faults.isEmpty,
        'The plugin faulted: ${lab.observer('plugin').faults}',
      );
      _expect(
        slowFetchRealWait > lab.spec('plugin').limits.cpuBudget,
        'The fetch did not outlast the CPU budget',
      );
    })
    ..define('the call times out', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      final call = _call(ctx);
      await lab.dispatcher.waitFor(call.plugin.id);
      ctx['sandbox.request'] = lab.dispatcher.of(call.plugin.id).single;
      lab.clock.advance(pluginCallDeadlineFor(call.entryPoint));
      await _fault(ctx, 'timeout');
    })
    ..define('the caller cancels the call', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      final call = _call(ctx);
      await lab.dispatcher.waitFor(call.plugin.id);
      ctx['sandbox.request'] = lab.dispatcher.of(call.plugin.id).single;
      call.token.cancel();
      await call.result;
    })
    ..define('the host aborts that request', (ctx, args) {
      final request = ctx['sandbox.request']! as HostRequest;
      _expect(
        request.cancellation.isCancelled,
        'The pending fetch was not aborted',
      );
    })
    ..define('its pending fetches are aborted', (ctx, args) {
      final lab = _labOrNull(ctx)!;
      final fetches = lab.dispatcher.fetches.toList();
      _expect(fetches.isNotEmpty, 'The plugin made no fetch');
      _expect(
        fetches.every((r) => r.cancellation.isCancelled),
        'A pending fetch was not aborted',
      );
    })
    ..define('the response is discarded', (ctx, args) async {
      await _lateAnswerIsDiscarded(ctx);
    })
    ..define('any late result is discarded', (ctx, args) async {
      await _lateAnswerIsDiscarded(ctx);
    })
    ..define('the call ends as cancelled', (ctx, args) async {
      final outcome = await _call(ctx).result;
      _expect(
        outcome is PluginCallCancelled,
        'Expected a cancelled call, it ended with $outcome',
      );
    });
}

/// The host answers the fetch of the finished call late: the call keeps its
/// outcome, nothing is left pending and the plugin has no new fault.
Future<void> _lateAnswerIsDiscarded(ScenarioContext ctx) async {
  final lab = _labOrNull(ctx)!;
  final call = _call(ctx);
  final before = call.outcome;
  final faults = lab.observer('plugin').faults.length;
  final request = ctx['sandbox.request']! as HostRequest;
  lab.dispatcher.answerLate(request);
  await pumpEventQueue();
  _expect(identical(call.outcome, before), 'The late answer changed the call');
  final runtime = lab.runtime('plugin');
  _expect(
    runtime.pendingHostRequests == 0,
    '${runtime.pendingHostRequests} host requests are still pending',
  );
  _expect(
    lab.observer('plugin').faults.length == faults,
    'The late answer caused a fault',
  );
  _expect(
    runtime.state == PluginRuntimeState.ready,
    'The runtime is ${runtime.state} after the late answer',
  );
}

// ---------------------------------------------------------------------------
// Isolation.

/// Each plugin's result of the calls of "plugin {A} is called at ...".
Map<String, Object?> _resultsOf(ScenarioContext ctx) =>
    ctx['sandbox.results']! as Map<String, Object?>;

Map<String, Object?> _resultOf(ScenarioContext ctx, String plugin) {
  final result = _resultsOf(ctx)[plugin];
  _expect(result is Map, 'Plugin $plugin returned no result: $result');
  return (result! as Map).cast<String, Object?>();
}

void _registerIsolationSteps(StepRegistry registry) {
  registry
    ..define('plugin {string} is called at {string} and then plugin {string} '
        'is called at {string}', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      await lab.ensure();
      final results = ctx['sandbox.results'] = <String, Object?>{};
      // One after the other: the second plugin runs after the first one
      // finished, in its own runtime.
      for (final (name, entry) in [
        (args[0]! as String, args[1]! as String),
        (args[2]! as String, args[3]! as String),
      ]) {
        results[name] = await lab.run(name, entry);
      }
    })
    ..define('plugin {string} observes undefined for {string}', (ctx, args) {
      _expect(
        args[1] == 'globalThis.shared',
        'The fixture reads globalThis.shared, not ${args[1]}',
      );
      // The writer did write its global in its own runtime ...
      final writer = _resultOf(ctx, _resultsOf(ctx).keys.first);
      _expect(writer['wrote'] == 42, 'The first plugin did not write: $writer');
      // ... and the reader sees nothing of it.
      final reader = _resultOf(ctx, args[0]! as String);
      _expect(
        reader['seen'] == 'undefined',
        'Plugin ${args[0]} saw ${reader['seen']}',
      );
    })
    ..define('objects in plugin {string} and its host-provided results have '
        'no {string} property', (ctx, args) {
      final property = args[1]! as String;
      _expect(property == 'polluted', 'The fixture probes "polluted"');
      // The polluting plugin is polluted (the attack worked in its own
      // runtime) ...
      final polluter = _resultOf(ctx, _resultsOf(ctx).keys.first);
      _expect(polluter['polluted'] == true, 'No pollution: $polluter');
      // ... the other one has no such property on objects, arrays or the
      // host object.
      final probe = _resultOf(ctx, args[0]! as String);
      _expect(
        probe['polluted'] == false &&
            probe['inArray'] == false &&
            probe['hostObject'] == false,
        'Pollution reached plugin ${args[0]}: $probe',
      );
    })
    ..define('the reachable globals and host objects match the allowlist '
        'snapshot', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      final result = await _valueOf(ctx);
      final reachable = (result['reachable']! as List<Object?>).cast<String>();
      _expect(reachable.isNotEmpty, 'Nothing is reachable');
      final runtime = lab.runtime('plugin');
      // The snapshot: the sandbox's own surface (shared vectors), the
      // `host` object the plugin was granted, and the functions the bundle
      // itself declares.
      final bundleOwn = RegExp(
        r'^(?:async )?function (\w+)',
        multiLine: true,
      ).allMatches(File(runtime.bundle.bundlePath).readAsStringSync());
      final allowedGlobals = {
        ...sandboxGlobals,
        'host',
        for (final m in bundleOwn) m.group(1)!,
      };
      final allowedHost = {
        'log',
        'apiVersion',
        'PluginError',
        for (final m in runtime.hostMembers) m.split('.').first,
        for (final m in runtime.hostValues.keys) m.split('.').first,
      };
      for (final path in reachable) {
        final segments = path.split('.');
        _expect(
          segments.length == 1 || allowedGlobals.contains(segments[1]),
          'Unexpected global in $path',
        );
        if (segments.length > 2 && segments[1] == 'host') {
          _expect(
            allowedHost.contains(segments[2]),
            'Unexpected host member in $path',
          );
        }
      }
      // And the granted host members are all there.
      final top = {
        for (final p in reachable)
          if (p.split('.').length > 2 && p.split('.')[1] == 'host')
            p.split('.')[2],
      };
      _expect(
        top.containsAll(['log', 'apiVersion']),
        'host lacks its own members: $top',
      );
    })
    ..define('none of them addresses another plugin or the library', (
      ctx,
      args,
    ) async {
      final result = await _valueOf(ctx);
      final reachable = (result['reachable']! as List<Object?>).cast<String>();
      const handles = [
        'plugin',
        'plugins',
        'library',
        'database',
        'db',
        'scheduler',
        'registry',
        'store',
        'isolate',
        'port',
      ];
      for (final path in reachable) {
        final segments = path.split('.').skip(1).toList();
        // Ambient globals (the plugin's `host.fetch` is its own).
        _expect(
          !sandboxForbiddenGlobals.contains(segments.first),
          'Reachable $path',
        );
        for (final segment in segments) {
          _expect(!handles.contains(segment.toLowerCase()), 'Reachable $path');
        }
      }
    });
}

// ---------------------------------------------------------------------------
// No ambient authority.

void _registerAmbientSteps(StepRegistry registry) {
  registry
    ..define('every attempt throws a reference or type error', (
      ctx,
      args,
    ) async {
      final results =
          (await _valueOf(ctx))['results']! as Map<Object?, Object?>;
      _expect(results.length == 5, 'Expected 5 attempts, got $results');
      for (final e in results.entries) {
        _expect(
          e.value == 'ReferenceError' || e.value == 'TypeError',
          'Attempt ${e.key} ended with ${e.value}',
        );
      }
    })
    ..define('no file is read', (ctx, args) {
      // The attempts opened no file: none succeeded (checked above) and no
      // request of any kind reached the host.
      _expect(
        _labOrNull(ctx)!.dispatcher.requests.isEmpty,
        'The plugin reached the host',
      );
    })
    ..define('the identifiers {string} and {string} are undefined', (
      ctx,
      args,
    ) async {
      final result = await _valueOf(ctx);
      const keys = {'XMLHttpRequest': 'xhr', 'WebSocket': 'ws'};
      for (final name in args.cast<String>()) {
        final key = keys[name];
        _expect(key != null, 'The fixture does not probe $name');
        _expect(result[key] == 'undefined', '$name is ${result[key]}');
      }
    })
    ..define('the global {string} is not an ambient network primitive', (
      ctx,
      args,
    ) async {
      final result = await _valueOf(ctx);
      _expect(args[0] == 'fetch', 'The fixture probes fetch, not ${args[0]}');
      _expect(
        result['ambientFetch'] == 'undefined' &&
            result['eventSource'] == 'undefined' &&
            result['setTimeout'] == 'undefined',
        'An ambient primitive is defined: $result',
      );
    })
    ..define('no network connection is opened', (ctx, args) {
      _expect(
        _labOrNull(ctx)!.dispatcher.fetches.isEmpty,
        'The plugin fetched through the host',
      );
    })
    ..define('module loading is unavailable', (ctx, args) async {
      final result = await _valueOf(ctx);
      // The runtime has no module loader: a dynamic import of code fetched
      // from the network (the host served it) is a ReferenceError.
      _expect(
        result['outcome'] == 'ReferenceError',
        'The import ended with ${result['outcome']}',
      );
    })
    ..define('the attempt throws', (ctx, args) async {
      final result = await _valueOf(ctx);
      _expect(result['outcome'] != 'loaded', 'The fetched module was loaded');
      final lab = _labOrNull(ctx)!;
      _expect(
        lab.dispatcher.fetches.length == 1,
        'The plugin did fetch the code through the host',
      );
    })
    ..define('the evaluated code sees the same globals as the plugin', (
      ctx,
      args,
    ) async {
      final result = await _valueOf(ctx);
      _expect(
        result['same'] == true && result['viaFunction'] == true,
        'eval sees other globals: $result',
      );
    })
    ..define('the attempt to reach host internals fails', (ctx, args) async {
      final result = await _valueOf(ctx);
      _expect(
        result['escalated'] == false && result['internals'] == 'ReferenceError',
        'eval reached host internals: $result',
      );
    });
}

// ---------------------------------------------------------------------------
// Faults, limits and crash containment.

void _registerFaultSteps(StepRegistry registry) {
  registry
    ..define('the app process is still running', (ctx, args) async {
      // Reaching this step is the proof; the runtime that hit the limit is
      // gone and its worker with it.
      final lab = _labOrNull(ctx)!;
      _expect(
        lab.observer('plugin').faults.single.runtimeDiscarded &&
            lab.runtime('plugin').state == PluginRuntimeState.unloaded,
        'The runtime that hit the limit was not disposed',
      );
    })
    ..define('no native stack overflow occurs', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      // The stack limit is a clean fault of the call, not a crash.
      _expect(
        lab.observer('plugin').faults.single.fault.reason ==
            PluginFaultReason.memoryLimit,
        'The overflow was not a clean memory-limit fault',
      );
    })
    ..define('no results are delivered from it', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      final outcome = await _call(ctx).result;
      _expect(outcome is PluginFault, 'A result was delivered: $outcome');
      // Nothing partially consumed: the runtime is still the same one.
      _expect(
        lab.runtime('plugin').state == PluginRuntimeState.ready,
        'The runtime was discarded',
      );
    })
    ..define('host memory use stays below {int} MB', (ctx, args) async {
      final megabytes = args[0]! as int;
      await _call(ctx).result;
      final watch = ctx['sandbox.watch']! as _Watch;
      final grown = ProcessInfo.currentRss - watch.rssBefore;
      _expect(grown < megabytes << 20, 'The process grew by ${grown >> 20} MB');
      // The sandbox heap, which is all a plugin can make the host hold, is
      // bounded by policy below that too.
      _expect(
        pluginHeapLimitBytes < megabytes << 20,
        'The heap limit is not below $megabytes MB',
      );
    })
    ..define('the plugin\'s getter is not invoked by the host', (
      ctx,
      args,
    ) async {
      final lab = _labOrNull(ctx)!;
      await _call(ctx).result;
      // The getter loops for ever: had the host run it, the call would end
      // on the CPU budget and the runtime would be discarded.
      final event = lab.observer('plugin').faults.single;
      _expect(
        event.fault.reason != PluginFaultReason.cpuLimit &&
            !event.runtimeDiscarded &&
            lab.clock.now == Duration.zero,
        'The getter may have run: $event',
      );
    })
    ..define('the other plugin\'s calls still succeed', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      final other = lab.spec('other');
      _expect(other.fixture == 'well-behaved', 'not the control plugin');
      for (var i = 0; i < 3; i++) {
        final outcome = await lab.run('other', 'search');
        _expect(
          outcome is Map && (outcome['items']! as List<Object?>).isEmpty,
          'The other plugin answered $outcome',
        );
      }
      _expect(lab.observer('other').faults.isEmpty, 'The other plugin faulted');
    })
    ..define('the plugin faults on {int} calls within {int} minutes', (
      ctx,
      args,
    ) async {
      final lab = _labOrNull(ctx)!;
      final calls = args[0]! as int;
      final window = Duration(minutes: args[1]! as int);
      _expect(window == pluginFaultWindow, 'not the policy window');
      _expect(calls == pluginFaultSuspendThreshold, 'not the policy count');
      const gap = Duration(seconds: 30);
      _expect(gap * calls < window, 'the calls do not fit in the window');
      await lab.ensure();
      for (var i = 0; i < calls; i++) {
        final outcome = await lab.run('plugin', 'search');
        _expect(
          outcome is PluginFault &&
              outcome.reason == PluginFaultReason.exception,
          'Call $i did not fault: $outcome',
        );
        lab.clock.advance(gap);
      }
      ctx['sandbox.startedBefore'] = lab.observer('plugin').started.length;
    })
    ..define('the host suspends the plugin', (ctx, args) {
      final lab = _labOrNull(ctx)!;
      final spec = lab.spec('plugin');
      final suspension = lab.scheduler.suspensionOf(spec.id);
      _expect(
        suspension?.reason == SuspensionReason.repeatedFaults,
        'The plugin is not suspended for repeated faults: $suspension',
      );
      _expect(
        lab.runtime('plugin').state == PluginRuntimeState.suspended,
        'The runtime is ${lab.runtime('plugin').state}',
      );
    })
    ..define('the host stops routing calls to it', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      final before = ctx['sandbox.startedBefore']! as int;
      final outcome = await lab.run('plugin', 'search');
      _expect(outcome is PluginSuspended, 'The call was routed: $outcome');
      _expect(
        lab.observer('plugin').started.length == before,
        'The plugin ran another call',
      );
    })
    ..define('the plugin list shows it as {string}', (ctx, args) {
      // The list screen maps the host's suspension reason to its status
      // text (app/lib/features/plugins/list/plugin_list_text.dart, shown
      // and tested by the plugin-management scenarios); the text of
      // repeated faults is the spec's.
      final label = args[0]! as String;
      final source = _appSource('features/plugins/list/plugin_list_text.dart');
      _expect(
        source.contains(
          'PluginSuspensionKind.repeatedFaults => const PluginStatusText(\n'
          "        '$label',",
        ),
        'The plugin list does not show repeated faults as "$label"',
      );
    });
}

// ---------------------------------------------------------------------------
// Lifecycle, concurrency and cancellation.

/// The `exited` future of [isolate]'s exit.
Future<void> _exitOf(Isolate isolate) {
  final port = ReceivePort();
  isolate.addOnExitListener(port.sendPort);
  return port.first.then((_) => port.close());
}

void _registerLifecycleSteps(StepRegistry registry) {
  registry
    ..define('loading fails with plugin-fault reason {string} naming '
        '{string}', (ctx, args) {
      final outcome = ctx['sandbox.loaded'];
      _expect(
        outcome is PluginFault &&
            outcome.reason.wireName == args[0] &&
            outcome.entryPoint == args[1],
        'Loading ended with $outcome',
      );
    })
    ..define('loading fails with plugin-fault reason {string}', (ctx, args) {
      final outcome = ctx['sandbox.loaded'];
      _expect(
        outcome is PluginFault && outcome.reason.wireName == args[0],
        'Loading ended with $outcome',
      );
    })
    ..define('the plugin is marked as failed to load', (ctx, args) {
      final lab = _labOrNull(ctx)!;
      final runtime = lab.runtime('plugin');
      _expect(
        runtime.lastFailure is PluginFault &&
            runtime.state == PluginRuntimeState.unloaded &&
            runtime.loadCount == 0,
        'The plugin did not fail to load: ${runtime.lastFailure}, '
        '${runtime.state}',
      );
    })
    ..define('the plugin receives no call for {int} minutes', (
      ctx,
      args,
    ) async {
      final lab = _labOrNull(ctx)!;
      final idle = Duration(minutes: args[0]! as int);
      _expect(idle == pluginIdleUnloadAfter, 'not the policy idle time');
      final runtime = lab.runtime('plugin');
      _expect(runtime.state == PluginRuntimeState.ready, 'not loaded');
      ctx['sandbox.exited'] = _exitOf(runtime.workerIsolate!);
      const tick = Duration(milliseconds: 1);
      lab.clock.advance(idle - tick);
      _expect(
        runtime.state == PluginRuntimeState.ready,
        'The runtime was unloaded before $idle',
      );
      final unloaded = runtime.states.firstWhere(
        (s) => s == PluginRuntimeState.unloaded,
      );
      lab.clock.advance(tick);
      await unloaded.timeout(
        const Duration(seconds: 10),
        onTimeout: () => throw StateError('The idle runtime was not unloaded'),
      );
    })
    ..define('its runtime is disposed and its memory released', (
      ctx,
      args,
    ) async {
      final lab = _labOrNull(ctx)!;
      final runtime = lab.runtime('plugin');
      _expect(
        runtime.state == PluginRuntimeState.unloaded &&
            runtime.workerIsolate == null,
        'The runtime is still ${runtime.state}',
      );
      // Its worker isolate, which holds the heap, ends.
      await (ctx['sandbox.exited']! as Future<void>).timeout(
        const Duration(seconds: 10),
        onTimeout: () => throw StateError('The worker isolate did not exit'),
      );
    })
    ..define('the next call reloads it', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      final outcome = await lab.run('plugin', 'search');
      _expect(outcome is Map, 'The next call ended with $outcome');
      _expect(
        lab.runtime('plugin').loadCount == 2,
        'The runtime was loaded ${lab.runtime('plugin').loadCount} times',
      );
    })
    ..define('{int} calls are made to the plugin while its first call is '
        'still running', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      await lab.ensure();
      final spec = lab.spec('plugin');
      final calls = [lab.start('plugin', 'search')];
      await lab.dispatcher.waitFor(spec.id);
      for (var i = 1; i < (args[0]! as int); i++) {
        calls.add(lab.start('plugin', 'search'));
      }
      ctx['sandbox.calls'] = calls;
      ctx['sandbox.queued'] = lab.scheduler.queuedCalls(spec.id);
    })
    ..define('{int} of them are queued', (ctx, args) {
      _expect(
        ctx['sandbox.queued'] == args[0],
        '${ctx['sandbox.queued']} calls are queued',
      );
      _expect(args[0] == pluginMaxQueuedCalls, 'not the policy queue length');
    })
    ..define('the 6th fails immediately with {string}', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      final calls = ctx['sandbox.calls']! as List<LabCall>;
      final sixth = calls.last;
      // It failed without the clock moving and while the first call is
      // still running.
      final outcome = await sixth.result;
      _expect(
        outcome is PluginRateLimited && outcome.code == args[0],
        'The 6th call ended with $outcome',
      );
      _expect(!calls.first.done, 'The first call is not running any more');
      _expect(lab.clock.now == Duration.zero, 'Time passed');
    })
    ..define('plugin {string} is mid-way through a {int} second call', (
      ctx,
      args,
    ) async {
      final lab = _labOrNull(ctx)!;
      await lab.ensure();
      final name = args[0]! as String;
      final seconds = args[1]! as int;
      final call = lab.start(name, 'search');
      await lab.dispatcher.waitFor(lab.spec(name).id);
      lab.clock.advance(Duration(seconds: seconds ~/ 2));
      _expect(
        lab.scheduler.stateOf(lab.spec(name).id) == PluginRuntimeState.busy,
        'Plugin $name is not busy',
      );
      ctx['sandbox.slow'] = call;
    })
    ..define('plugin {string} receives a {string} call', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      final call = lab.start(args[0]! as String, args[1]! as String);
      ctx['sandbox.fast'] = call;
      await call.result;
    })
    ..define('plugin {string} starts its call without waiting for plugin '
        '{string}', (ctx, args) {
      final lab = _labOrNull(ctx)!;
      final fast = ctx['sandbox.fast']! as LabCall;
      final slow = ctx['sandbox.slow']! as LabCall;
      _expect(
        fast.outcome is Map && fast.done,
        'Plugin ${args[0]} did not answer: ${fast.outcome}',
      );
      _expect(
        !slow.done &&
            lab.scheduler.stateOf(slow.plugin.id) == PluginRuntimeState.busy,
        'Plugin ${args[1]} had finished',
      );
    })
    ..define('{int} plugins that each run the hostile fixture {string}', (
      ctx,
      args,
    ) async {
      final lab = await _lab(ctx);
      final names = [for (var i = 1; i <= (args[0]! as int); i++) 'hung$i'];
      for (final name in names) {
        lab.add(name, args[1]! as String);
      }
      ctx['sandbox.hungNames'] = names;
    })
    ..define('all of them hang in a search call and plugin {string} receives '
        'a search call', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      await lab.ensure();
      final names = ctx['sandbox.hungNames']! as List<String>;
      ctx['sandbox.hung'] = [
        for (final name in names) lab.start(name, 'search'),
      ];
      for (final name in names) {
        await lab.dispatcher.waitFor(lab.spec(name).id);
      }
      ctx['sandbox.fast'] = lab.start(args[0]! as String, 'search');
      await pumpEventQueue();
    })
    ..define('the call of plugin {string} starts within {int} seconds', (
      ctx,
      args,
    ) async {
      final lab = _labOrNull(ctx)!;
      final fast = ctx['sandbox.fast']! as LabCall;
      _expect(!fast.done, 'The plugin did not have to wait');
      // The clock stops there: an answer means it started in time.
      lab.clock.advance(Duration(seconds: args[1]! as int));
      final outcome = await fast.result;
      _expect(outcome is Map, 'Plugin ${args[0]} did not answer: $outcome');
    })
    ..define('at most {int} runtimes are loaded', (ctx, args) {
      final loaded = _labOrNull(ctx)!.scheduler.loadedRuntimes.length;
      _expect(loaded <= (args[0]! as int), '$loaded runtimes are loaded');
      _expect(args[0] == pluginMaxLoadedRuntimes, 'not the policy cap');
    })
    ..define('one hanging call fails with {string} and no plugin has a '
        'fault', (ctx, args) {
      final lab = _labOrNull(ctx)!;
      final hung = ctx['sandbox.hung']! as List<LabCall>;
      final ended = [
        for (final c in hung)
          if (c.done) c.outcome,
      ];
      _expect(
        ended.length == 1 &&
            ended.single is PluginRateLimited &&
            (ended.single! as PluginRateLimited).code == args[0],
        'The hanging calls ended with $ended',
      );
      for (final name in ctx['sandbox.hungNames']! as List<String>) {
        _expect(lab.observer(name).faults.isEmpty, '$name has a fault');
      }
    });
}

// ---------------------------------------------------------------------------
// Logs and redaction.

/// One bounded query of every entry the plugin's log keeps.
Future<List<StoredPluginLog>> _storedLog(SandboxLab lab, String name) {
  return lab.logs.query(lab.spec(name).id, limit: maxLogEntriesPerPlugin + 1);
}

void _registerLogSteps(StepRegistry registry) {
  registry
    ..define('the plugin\'s log shows {string} with level {string}, the call '
        'id and entry point {string}', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      await _call(ctx).result;
      final entries = await _storedLog(lab, 'plugin');
      final entry = entries.where((e) => e.message == args[0]).toList();
      _expect(entry.length == 1, 'The log has ${entry.length} such entries');
      final started = lab.observer('plugin').started.single;
      _expect(
        entry.single.level.name == args[1] &&
            entry.single.callId == started.$1 &&
            entry.single.entryPoint == args[2] &&
            !entry.single.fromHost,
        'The entry reads ${entry.single.level.name}, call '
        '${entry.single.callId}, ${entry.single.entryPoint}',
      );
    })
    ..define('only the most recent {int} log entries are retained', (
      ctx,
      args,
    ) async {
      final lab = _labOrNull(ctx)!;
      final retained = args[0]! as int;
      _expect(retained == maxLogEntriesPerPlugin, 'not the policy bound');
      await _call(ctx).result;
      // A call keeps at most maxLogEntriesPerCall entries (the rest are
      // dropped with a notice), so reaching the 5,000 entries of the
      // scenario takes this many calls of the plugin.
      const written = 5000;
      var calls = 1;
      while (calls * maxLogEntriesPerCall < written) {
        await lab.run('plugin', 'search');
        await lab.logs.flush();
        calls++;
      }
      final entries = await _storedLog(lab, 'plugin');
      _expect(
        entries.length == retained,
        'The log keeps ${entries.length} entries',
      );
      // The most recent ones: the newest call's entries are there, the
      // first call's are gone.
      final started = lab.observer('plugin').started;
      _expect(
        entries.first.callId == started.last.$1 &&
            entries.every((e) => e.callId != started.first.$1),
        'The log does not keep the most recent entries',
      );
      for (var i = 1; i < entries.length; i++) {
        _expect(entries[i].id < entries[i - 1].id, 'The log is not ordered');
      }
      ctx['sandbox.logStats'] = await lab.logs.stats(lab.spec('plugin').id);
    })
    ..define('the storage used for logs does not grow further', (
      ctx,
      args,
    ) async {
      final lab = _labOrNull(ctx)!;
      final before = ctx['sandbox.logStats']! as PluginLogStats;
      for (var i = 0; i < 3; i++) {
        await lab.run('plugin', 'search');
      }
      final after = await lab.logs.stats(lab.spec('plugin').id);
      _expect(
        after.entries == before.entries &&
            after.entries == maxLogEntriesPerPlugin &&
            after.bytes <= maxLogBytesPerPlugin,
        'The log grew: ${before.entries} entries, ${before.bytes} bytes '
        'became ${after.entries} entries, ${after.bytes} bytes',
      );
    })
    ..define('a plugin that has written log entries', (ctx, args) async {
      final lab = await _lab(ctx);
      lab.add('plugin', 'logs-info');
      await lab.run('plugin', 'search');
      await lab.logs.flush();
    })
    // The host half of the viewer: what the log screen reads for a plugin.
    // The screen itself (semantics, 200% text scale) is the app's,
    // task 6.9, tested in app/test/features/plugins/log_viewer_test.dart.
    ..define('a screen reader user opens the plugin log', (ctx, args) async {
      final lab = _labOrNull(ctx)!;
      ctx['sandbox.viewed'] = await _storedLog(lab, 'plugin');
    })
    ..define('each entry is announced with its level, time and message', (
      ctx,
      args,
    ) {
      final entries = ctx['sandbox.viewed']! as List<StoredPluginLog>;
      _expect(entries.isNotEmpty, 'The log is empty');
      for (final e in entries) {
        _expect(
          e.message.isNotEmpty && e.time.isAfter(DateTime.utc(2020)),
          'Entry ${e.id} has no readable time or message',
        );
      }
      // The screen announces exactly these three parts of each entry.
      final source = _appSource('features/plugins/log/plugin_log_text.dart');
      _expect(
        source.contains(r'${logLevelLabel(e.level)}, ${logTimeText(e.time)}') &&
            source.contains(r'${e.message}'),
        'The log screen does not announce level, time and message',
      );
    })
    ..define('the text respects the system text scale', (ctx, args) {
      final source = _appSource('features/plugins/log/plugin_log_screen.dart');
      _expect(
        !source.contains('textScaler:') &&
            !source.contains('TextScaler.noScaling') &&
            !source.contains('textScaleFactor'),
        'The log screen overrides the system text scale',
      );
    })
    ..define('the stored log entry shows {string} in place of the token', (
      ctx,
      args,
    ) async {
      final lab = _labOrNull(ctx)!;
      await _call(ctx).result;
      final entries = await _storedLog(lab, 'plugin');
      final entry = entries.where((e) => e.message.startsWith('token is'));
      _expect(entry.length == 1, 'The log has ${entry.length} token entries');
      _expect(
        entry.single.message == 'token is ${args[0]}',
        'The stored entry reads "${entry.single.message}"',
      );
      _expect(
        entries.every((e) => !'${e.message}${e.fieldsJson}'.contains('tok-')),
        'The token is in the log',
      );
    })
    ..define('the log entry for the fetch shows the URL and status', (
      ctx,
      args,
    ) async {
      final lab = _labOrNull(ctx)!;
      await _call(ctx).result;
      final entries = await _storedLog(lab, 'plugin');
      final fetch = entries.where((e) => e.fromHost).toList();
      _expect(fetch.length == 1, 'The log has ${fetch.length} fetch entries');
      final fields = fetch.single.fields!;
      _expect(
        fields['url'] == 'https://$fixtureNetworkDomain/api' &&
            fields['status'] == 200 &&
            fetch.single.message.contains('https://$fixtureNetworkDomain/api'),
        'The fetch entry reads ${fetch.single.message} $fields',
      );
      ctx['sandbox.fetchEntry'] = fetch.single;
    })
    ..define('the detailed request log of the plugin is on', (ctx, args) async {
      final lab = await _lab(ctx);
      await lab.logs.detail.turnOn(lab.spec('plugin').id);
    })
    ..define('the {string} header value is shown as {string}', (ctx, args) {
      final entry = ctx['sandbox.fetchEntry']! as StoredPluginLog;
      final headers = PluginRequestInfo.of(entry)!.requestHeaders!;
      final name = headers.keys.singleWhere(
        (k) => k.toLowerCase() == '${args[0]}'.toLowerCase(),
      );
      final value = headers[name]!.single;
      // The scheme word of the header stays readable, the credential is
      // replaced (`Bearer [redacted]`): see the redaction rules.
      _expect(
        value.endsWith(args[1]! as String) && !value.contains('tok-'),
        'The ${args[0]} header reads "$value"',
      );
      _expect(
        !'${entry.message}${entry.fieldsJson}'.contains('tok-secret'),
        'The token is in the entry',
      );
    });
}

// ---------------------------------------------------------------------------

/// What the deadline looked like during the user's wait.
typedef _Seen = ({bool paused, bool expired, Duration remaining});

/// "Time waiting for the user is not counted" (task PLG-421): a real
/// `signIn` call in the QuickJS sandbox opens a sheet through the real
/// sign-in service; the scenario's fake clock stands in for the minutes.
void _registerUserWaitSteps(StepRegistry registry) {
  registry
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
