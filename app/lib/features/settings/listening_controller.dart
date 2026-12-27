import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/watched_folder_hook.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/platform/listening/speech_window_recogniser_provider.dart';
import 'package:golpo_core/golpo_core.dart';

/// What the switch is doing right now.
enum ListeningStep {
  /// Nothing; the listener can act.
  idle,

  /// Asking the device what it can do.
  checking,

  /// The question before language data is loaded is open.
  asking,

  /// The system asks for its permission or loads language data.
  loading,
}

/// What stops listening, or what is wrong with it, in order of the words the
/// section shows.
enum ListeningSwitchProblem {
  /// The device or system version has no speech recognition of its own.
  deviceUnsupported,

  /// The device cannot recognise the language.
  languageUnsupported,

  /// The listener refused the permission; only the system settings help.
  permissionRefused,

  /// The switch is on but the permission is gone; Golpo can ask again.
  permissionLost,

  /// The language data is missing: refused, failed, or gone later.
  downloadMissing,
}

/// What the switch shows (locate-by-listening design D9).
final class ListeningSwitchState {
  /// Creates the state.
  const ListeningSwitchState({
    required this.on,
    this.support,
    this.step = ListeningStep.idle,
    this.attemptFailed = false,
  });

  /// The stored switch. A lost permission or language data does not change
  /// it: the section says so, the switch does not turn itself off.
  final bool on;

  /// What the device answered last; null before the first check.
  final SpeechSupport? support;

  /// What is going on.
  final ListeningStep step;

  /// The last try to load language data was refused or failed.
  final bool attemptFailed;

  /// What the section says is wrong, if anything.
  ListeningSwitchProblem? get problem => switch (support) {
    SpeechSupport.deviceUnsupported => ListeningSwitchProblem.deviceUnsupported,
    SpeechSupport.languageUnsupported =>
      ListeningSwitchProblem.languageUnsupported,
    SpeechSupport.permissionRefused => ListeningSwitchProblem.permissionRefused,
    SpeechSupport.needsPermission when on =>
      ListeningSwitchProblem.permissionLost,
    SpeechSupport.needsDownload when on || attemptFailed =>
      ListeningSwitchProblem.downloadMissing,
    _ => attemptFailed ? ListeningSwitchProblem.downloadMissing : null,
  };

  /// Whether the listener may touch the switch: not while something runs, and
  /// not to turn on what this device cannot do (turning off always works).
  bool get canChange =>
      step == ListeningStep.idle &&
      (on ||
          switch (problem) {
            ListeningSwitchProblem.deviceUnsupported ||
            ListeningSwitchProblem.languageUnsupported ||
            ListeningSwitchProblem.permissionRefused => false,
            _ => true,
          });

  /// A copy with the given parts changed.
  ListeningSwitchState copyWith({
    bool? on,
    SpeechSupport? support,
    ListeningStep? step,
    bool? attemptFailed,
  }) => ListeningSwitchState(
    on: on ?? this.on,
    support: support ?? this.support,
    step: step ?? this.step,
    attemptFailed: attemptFailed ?? this.attemptFailed,
  );
}

/// Whether Settings shows the switch: on iPhone only. Android gets it with
/// task 4.3, after the owner's answer on the microphone question (design D6).
final listeningSwitchShownProvider = Provider<bool>(
  (ref) =>
      ref.watch(watchedFolderPlatformProvider) == WatchedFolderPlatform.ios,
);

/// The language the switch asks the device about: the app's, because Settings
/// has no text. A text in another language is handled by the Text tab.
final listeningLanguageProvider = Provider<String>(
  (ref) => PlatformDispatcher.instance.locale.toLanguageTag(),
);

/// The switch "Find the place by listening", stored on this device (key
/// `companion.listening`, not in the backup).
final listeningSettingProvider = FutureProvider<ListeningSetting>(
  (ref) async => ListeningSetting(
    DriftSettingsStore(await ref.watch(libraryDatabaseProvider.future)),
  ),
);

/// The switch and what the device says about it. The Text tab and the
/// listening service read [listeningEnabledProvider].
final listeningSwitchProvider =
    AsyncNotifierProvider<ListeningSwitchController, ListeningSwitchState>(
      ListeningSwitchController.new,
    );

/// Whether the listener turned listening on. False while the switch is being
/// read, so nothing runs before it is known. The device's answer is separate:
/// a lost permission leaves this true and makes the recognition itself say
/// "not available".
final listeningEnabledProvider = Provider<bool>(
  (ref) => ref.watch(listeningSwitchProvider).value?.on ?? false,
);

/// Reads and changes [listeningSwitchProvider].
class ListeningSwitchController extends AsyncNotifier<ListeningSwitchState> {
  @override
  Future<ListeningSwitchState> build() async => ListeningSwitchState(
    on: await (await ref.watch(listeningSettingProvider.future)).isOn(),
  );

  SpeechWindowRecogniser get _recogniser =>
      ref.read(speechWindowRecogniserProvider);

  ListeningSwitchState get _now =>
      state.value ?? const ListeningSwitchState(on: false);

  void _set(ListeningSwitchState next) => state = AsyncData(next);

  /// Asks the device what it can do and shows it. Cheap: no question, no
  /// permission, no download. Called when the section shows and when the app
  /// comes back (the listener may have been in the system settings).
  Future<void> recheck() async {
    final current = await future;
    if (current.step != ListeningStep.idle) return;
    final support = await _recogniser.support(
      ref.read(listeningLanguageProvider),
    );
    final latest = _now;
    // Something started while the device was asked: it knows better.
    if (latest.step != ListeningStep.idle) return;
    _set(latest.copyWith(support: support));
  }

  /// The listener turns the switch on. Reads `support`, then does only what is
  /// needed: the question before language data, or the system's permission.
  Future<void> turnOn() async {
    final current = await future;
    if (!current.canChange || current.on) return;
    _set(current.copyWith(step: ListeningStep.checking, attemptFailed: false));
    final support = await _recogniser.support(
      ref.read(listeningLanguageProvider),
    );
    await _continueWith(support);
  }

  /// The listener turns the switch off: a running recognition is cancelled,
  /// places already found stay.
  Future<void> turnOff() async {
    final current = await future;
    if (current.step != ListeningStep.idle || !current.on) return;
    await (await ref.read(listeningSettingProvider.future)).setOn(on: false);
    _set(current.copyWith(on: false, attemptFailed: false));
    await _recogniser.cancel();
  }

  /// The answer to the question before language data is loaded.
  Future<void> answerDownload({required bool yes}) async {
    final current = await future;
    if (current.step != ListeningStep.asking) return;
    if (!yes) {
      _set(current.copyWith(step: ListeningStep.idle, attemptFailed: true));
      return;
    }
    await _prepare();
  }

  /// The way to try again: asks the question again, or asks for the
  /// permission again, or runs the whole turning on.
  Future<void> tryAgain() async {
    final current = await future;
    if (current.step != ListeningStep.idle) return;
    if (!current.on) return turnOn();
    switch (current.problem) {
      case ListeningSwitchProblem.downloadMissing:
        _set(current.copyWith(step: ListeningStep.asking));
      case ListeningSwitchProblem.permissionLost:
        await _prepare();
      case _:
        await recheck();
    }
  }

  Future<void> _continueWith(SpeechSupport support) async {
    final current = _now;
    switch (support) {
      case SpeechSupport.ready:
        await _switchOn(current.copyWith(support: support));
      case SpeechSupport.needsDownload:
        _set(current.copyWith(support: support, step: ListeningStep.asking));
      case SpeechSupport.needsPermission:
        await _prepare();
      case SpeechSupport.permissionRefused ||
          SpeechSupport.languageUnsupported ||
          SpeechSupport.deviceUnsupported:
        _set(current.copyWith(support: support, step: ListeningStep.idle));
    }
  }

  /// The system asks for its permission and loads the language data; only
  /// called after the listener agreed to both.
  Future<void> _prepare() async {
    _set(_now.copyWith(step: ListeningStep.loading));
    final support = await _recogniser.prepare(
      ref.read(listeningLanguageProvider),
    );
    final current = _now;
    switch (support) {
      case SpeechSupport.ready:
        await _switchOn(current.copyWith(support: support));
      case SpeechSupport.needsDownload:
        // Permission came, the data did not (offline, refused by the system).
        _set(
          current.copyWith(
            support: support,
            step: ListeningStep.idle,
            attemptFailed: true,
          ),
        );
      case _:
        _set(current.copyWith(support: support, step: ListeningStep.idle));
    }
  }

  Future<void> _switchOn(ListeningSwitchState next) async {
    await (await ref.read(listeningSettingProvider.future)).setOn(on: true);
    _set(
      next.copyWith(on: true, step: ListeningStep.idle, attemptFailed: false),
    );
  }
}
