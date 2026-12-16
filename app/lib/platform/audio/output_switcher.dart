import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:golpo_core/golpo_core.dart';

/// The method channel of the Android system output switcher (task 7.18),
/// implemented by `OutputSwitcherChannel.kt`.
const outputSwitcherChannelName = 'me.nafiulis.golpo/output_switcher';

/// How the Android side tries to move audio, by API level. The Kotlin channel
/// ends each strategy in the next resort that applies (see its class
/// documentation); this only picks where to start.
enum OutputSwitchStrategy {
  /// API 34 and later: `MediaRouter2` transfer, then
  /// `showSystemOutputSwitcher()`.
  mediaRouter2,

  /// API 33: the legacy `MediaRouter`, then the Settings media output panel.
  mediaOutputPanel,

  /// API 26 to 32: the legacy `MediaRouter`, then the Bluetooth settings.
  legacyRouter;

  /// The wire name the Kotlin side reads.
  String get wireName => name;
}

/// The strategy for the Android API level [sdkInt].
OutputSwitchStrategy outputSwitchStrategyFor(int sdkInt) => switch (sdkInt) {
  >= 34 => OutputSwitchStrategy.mediaRouter2,
  33 => OutputSwitchStrategy.mediaOutputPanel,
  _ => OutputSwitchStrategy.legacyRouter,
};

/// Marks a deliberate route change, so the noisy-audio handling does not read
/// it as an unplugged headset. The engine pauses on `BecomingNoisy` (and never
/// resumes); moving audio from Bluetooth to the speaker on purpose must keep
/// playing. [active] is true while a switch runs and for [grace] after it, the
/// time the platform may still announce the change.
final class DeliberateSwitchGuard {
  /// Creates a guard; [now] is the test clock.
  DeliberateSwitchGuard({
    this.grace = const Duration(seconds: 3),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// How long after a switch ends a route change still counts as part of it.
  final Duration grace;
  final DateTime Function() _now;
  var _running = 0;
  DateTime? _until;

  /// Whether a deliberate switch is running or has just ended.
  bool get active {
    if (_running > 0) return true;
    final until = _until;
    return until != null && _now().isBefore(until);
  }

  /// Runs [body] as a deliberate switch.
  Future<T> run<T>(Future<T> Function() body) async {
    _running++;
    try {
      return await body();
    } finally {
      _running--;
      _until = _now().add(grace);
    }
  }
}

/// The `switcher` of `AudioSessionLocalOutputPort` on Android: asks the
/// Kotlin channel to move audio to the device [id] and maps its answer to an
/// [OutputSwitchOutcome]. Anywhere but Android it answers
/// [OutputSwitchOutcome.failed] (iOS has the route picker view instead).
final class AndroidOutputSwitcher {
  /// Creates the switcher; [channel], [android] and [guard] are test seams.
  AndroidOutputSwitcher({MethodChannel? channel, bool? android, this.guard})
    : _channel = channel ?? const MethodChannel(outputSwitcherChannelName),
      _android =
          android ??
          (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  final MethodChannel _channel;
  final bool _android;

  /// Told about each switch, so noisy-audio handling can ignore it.
  final DeliberateSwitchGuard? guard;
  int? _sdkInt;

  /// Moves audio to the platform device [id]. Never throws.
  Future<OutputSwitchOutcome> call(String id) async {
    if (!_android) return OutputSwitchOutcome.failed;
    Future<OutputSwitchOutcome> run() async {
      try {
        final strategy = outputSwitchStrategyFor(await _sdk());
        final answer = await _channel.invokeMapMethod<String, Object?>(
          'switchTo',
          {'id': id, 'strategy': strategy.wireName},
        );
        return outputSwitchOutcomeOf(answer);
      } on Object catch (error) {
        debugPrint('Output switch failed: $error');
        return OutputSwitchOutcome.failed;
      }
    }

    final guard = this.guard;
    return guard == null ? run() : guard.run(run);
  }

  Future<int> _sdk() async =>
      _sdkInt ??= await _channel.invokeMethod<int>('sdkInt') ?? 0;
}

/// The outcome in the channel's [answer] (`outcome`, `via`, `reason`); an
/// unreadable answer is [OutputSwitchOutcome.failed]. Logs the way it went.
OutputSwitchOutcome outputSwitchOutcomeOf(Map<String, Object?>? answer) {
  if (answer == null) return OutputSwitchOutcome.failed;
  final outcome = switch (answer['outcome']) {
    'moved' => OutputSwitchOutcome.moved,
    'systemSwitcherOpened' => OutputSwitchOutcome.systemSwitcherOpened,
    _ => OutputSwitchOutcome.failed,
  };
  debugPrint(
    'Output switch: ${outcome.name} via ${answer['via']}'
    '${answer['reason'] == null ? '' : ' (${answer['reason']})'}',
  );
  return outcome;
}
