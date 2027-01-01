import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/watched_folder_hook.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/platform/listening/speech_window_recogniser_provider.dart';
import 'package:golpo/widgets/resume_observer.dart';
import 'package:golpo_core/golpo_core.dart';

/// What the switch is doing right now.
enum ListeningStep {
  /// Nothing; the listener can act.
  idle,

  /// Asking the device what it can do.
  checking,

  /// Android only: Golpo's explanation is open, before Android asks whether
  /// Golpo may record audio (design D6).
  explaining,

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

  /// Android only: a safeguard against the microphone ended listening on this
  /// device ([SpeechSupport.microphoneRisk]).
  microphoneRisk,

  /// The device cannot recognise the language. Only a note: it never keeps
  /// the switch off.
  languageUnsupported,

  /// The listener refused the permission; only the system settings help.
  permissionRefused,

  /// The switch is on but the permission is gone; Golpo can ask again.
  permissionLost,

  /// The language data is missing: refused, failed, or gone later.
  downloadMissing,
}

/// What the switch shows (locate-by-listening design D9 and D9g).
final class ListeningSwitchState {
  /// Creates the state.
  const ListeningSwitchState({
    required this.on,
    this.unasked = false,
    this.support,
    this.language,
    this.step = ListeningStep.idle,
    this.attemptFailed = false,
  });

  /// The listener has said yes, so Golpo listens. A lost permission or language
  /// data does not change it: the section says so, the switch does not turn
  /// itself off.
  final bool on;

  /// The listener has not chosen yet. Nothing listens before the question in
  /// the Text tab is answered.
  final bool unasked;

  /// What the switch in Settings shows: on unless the listener has turned it
  /// off or this device cannot do it.
  bool get shownOn => on || unasked && !_impossible;

  /// What the device answered last; null before the first check.
  final SpeechSupport? support;

  /// The language [support] is about: the one that is ready, or else the one
  /// that was asked about first. Null before the first check.
  final String? language;

  /// What is going on.
  final ListeningStep step;

  /// The last try to load language data was refused or failed.
  final bool attemptFailed;

  /// What the section says is wrong, if anything.
  ListeningSwitchProblem? get problem => switch (support) {
    SpeechSupport.deviceUnsupported => ListeningSwitchProblem.deviceUnsupported,
    SpeechSupport.microphoneRisk => ListeningSwitchProblem.microphoneRisk,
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
  bool get canChange => step == ListeningStep.idle && (on || !_impossible);

  bool get _impossible => switch (problem) {
    // A language the device does not know is a note, not a stop: the switch
    // still works for books in other languages.
    ListeningSwitchProblem.deviceUnsupported ||
    ListeningSwitchProblem.microphoneRisk ||
    ListeningSwitchProblem.permissionRefused => true,
    _ => false,
  };

  /// A copy with the given parts changed. A new [on] is a choice.
  ListeningSwitchState copyWith({
    bool? on,
    SpeechSupport? support,
    String? language,
    ListeningStep? step,
    bool? attemptFailed,
  }) => ListeningSwitchState(
    on: on ?? this.on,
    unasked: on == null && unasked,
    support: support ?? this.support,
    language: language ?? this.language,
    step: step ?? this.step,
    attemptFailed: attemptFailed ?? this.attemptFailed,
  );
}

/// Whether this is Android, where the system asks for the microphone although
/// Golpo gives it only the book's own audio (design D6).
final listeningOnAndroidProvider = Provider<bool>(
  (ref) =>
      ref.watch(watchedFolderPlatformProvider) == WatchedFolderPlatform.android,
);

/// Whether Settings shows the switch: on iPhone, and on Android 13 and later
/// (design D6; while Android is being asked, not yet).
final listeningSwitchShownProvider = Provider<bool>(
  (ref) => switch (ref.watch(watchedFolderPlatformProvider)) {
    WatchedFolderPlatform.ios => true,
    WatchedFolderPlatform.android =>
      ref.watch(listeningOfferedProvider).value ?? false,
    WatchedFolderPlatform.other => false,
  },
);

/// The app's language: asked about only when no linked text says its own.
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
/// The languages whose data the listener said no to while listening was on
/// (LOC-613): the estimate serves there, and Golpo does not ask again until the
/// switch is turned off and on in Settings. Apart from the switch, so that the
/// switch is known as early as before.
final listeningDeclinedProvider =
    AsyncNotifierProvider<ListeningDeclinedController, Set<String>>(
      ListeningDeclinedController.new,
    );

/// See [listeningDeclinedProvider].
class ListeningDeclinedController extends AsyncNotifier<Set<String>> {
  @override
  Future<Set<String>> build() async =>
      (await ref.watch(listeningSettingProvider.future)).declinedLanguages();

  /// Remembers a no to [language].
  Future<void> add(String language) async {
    final current = await future;
    await (await ref.read(listeningSettingProvider.future))
        .declineLanguage(language);
    state = AsyncData({...current, language});
  }

  /// Forgets them all.
  Future<void> forget() async {
    if ((await future).isEmpty) return;
    await (await ref.read(listeningSettingProvider.future)).forgetDeclined();
    state = const AsyncData({});
  }
}

final listeningSwitchProvider =
    AsyncNotifierProvider<ListeningSwitchController, ListeningSwitchState>(
      ListeningSwitchController.new,
    );

/// Asks the device again what it can do ([ListeningSwitchController.recheck])
/// when something begins to show the switch or its state, and when the app
/// comes back from the system settings, where the permission may have changed.
/// Once for the overview of Settings and the page on top of it.
final listeningRecheckProvider = Provider.autoDispose<void>((ref) {
  // Android says a moment later whether there is a switch.
  if (!ref.watch(listeningSwitchShownProvider)) return;
  void recheck() {
    if (!ref.mounted) return;
    unawaited(ref.read(listeningSwitchProvider.notifier).recheck());
  }

  final observer = ResumeObserver(recheck);
  WidgetsBinding.instance.addObserver(observer);
  ref.onDispose(() => WidgetsBinding.instance.removeObserver(observer));
  unawaited(Future.microtask(recheck));
});

/// Whether the listener wants listening. False while the switch is being read
/// and before the question is answered, so nothing runs before it is known. The device's answer is separate:
/// a lost permission leaves this true and makes the recognition itself say
/// "not available".
final listeningEnabledProvider = Provider<bool>(
  (ref) => ref.watch(listeningSwitchProvider).value?.on ?? false,
);

/// The last attempts to listen, in memory for as long as the app runs or the
/// switch is on: nothing of them is stored.
final listeningAttemptLogProvider = Provider<ListeningAttemptLog>(
  (ref) => ListeningAttemptLog(),
);

/// The attempts of [listeningAttemptLogProvider] as they are now, newest first.
final listeningAttemptsProvider =
    NotifierProvider.autoDispose<_Attempts, List<ListeningAttempt>>(
      _Attempts.new,
    );

class _Attempts extends Notifier<List<ListeningAttempt>> {
  @override
  List<ListeningAttempt> build() {
    final log = ref.watch(listeningAttemptLogProvider);
    final changes = log.changes.listen((attempts) => state = attempts);
    ref.onDispose(changes.cancel);
    return log.attempts;
  }
}

/// Reads and changes [listeningSwitchProvider].
class ListeningSwitchController extends AsyncNotifier<ListeningSwitchState> {
  @override
  Future<ListeningSwitchState> build() async {
    final setting = await ref.watch(listeningSettingProvider.future);
    final choice = await setting.choice();
    return ListeningSwitchState(
      on: choice == ListeningChoice.on,
      unasked: choice == ListeningChoice.unasked,
    );
  }

  /// What the device says for the languages of the linked texts, or for the
  /// app's language when no text is linked (design D3). One ready language is
  /// enough. Otherwise the answer that matters most wins: the device cannot
  /// (a stop), the permission, language data to load, and last a language the
  /// device does not know.
  Future<({SpeechSupport support, String language, Set<String> all})>
  _ask() async {
    final db = await ref.read(libraryDatabaseProvider.future);
    var languages = await linkedTextLanguages(db);
    if (languages.isEmpty) languages = [ref.read(listeningLanguageProvider)];
    int rank(SpeechSupport s) => switch (s) {
      SpeechSupport.ready => 0,
      SpeechSupport.microphoneRisk => 1,
      SpeechSupport.deviceUnsupported => 2,
      SpeechSupport.permissionRefused => 3,
      SpeechSupport.needsPermission => 4,
      SpeechSupport.needsDownload => 5,
      SpeechSupport.languageUnsupported => 6,
    };
    var best = (
      support: await _recogniser.support(languages.first),
      language: languages.first,
    );
    for (final language in languages.skip(1)) {
      if (best.support == SpeechSupport.ready) break;
      final support = await _recogniser.support(language);
      if (rank(support) < rank(best.support)) {
        best = (support: support, language: language);
      }
    }
    return (
      support: best.support,
      language: best.language,
      all: languages.toSet(),
    );
  }

  Set<String> _inUse = const {};

  /// The listener said yes in the Text tab: language data that did not come,
  /// or not yet, does not take that back.
  bool _askedInText = false;

  SpeechWindowRecogniser get _recogniser =>
      ref.read(speechWindowRecogniserProvider);

  ListeningSwitchState get _now =>
      state.value ?? const ListeningSwitchState(on: false);

  void _set(ListeningSwitchState next) => state = AsyncData(next);

  Future<void> _store({required bool on}) async =>
      (await ref.read(listeningSettingProvider.future)).setOn(on: on);

  /// Asks the device what it can do and shows it. Cheap: no question, no
  /// permission, no download. Called when the section shows and when the app
  /// comes back (the listener may have been in the system settings).
  Future<void> recheck() async {
    final current = await future;
    if (current.step != ListeningStep.idle) return;
    final asked = await _ask();
    final latest = _now;
    // Something started while the device was asked: it knows better.
    if (latest.step != ListeningStep.idle) return;
    _inUse = asked.all;
    _set(latest.copyWith(support: asked.support, language: asked.language));
    if (asked.support == SpeechSupport.microphoneRisk) await stopForGood();
  }

  /// Android only: a safeguard against the microphone ended listening on this
  /// device. The switch goes off and cannot go on again; Settings says why.
  Future<void> stopForGood() async {
    final current = await future;
    if (current.on || current.unasked) {
      await _store(on: false);
      ref.read(listeningAttemptLogProvider).clear();
    }
    _set(
      _now.copyWith(
        on: false,
        support: SpeechSupport.microphoneRisk,
        step: ListeningStep.idle,
        attemptFailed: false,
      ),
    );
  }

  /// The listener turns the switch on. Reads `support`, then does only what is
  /// needed: the question before language data, or the system's permission.
  Future<void> turnOn() async {
    final current = await future;
    if (!current.canChange || current.on) return;
    _askedInText = false;
    await ref.read(listeningDeclinedProvider.notifier).forget();
    _set(_now.copyWith(step: ListeningStep.checking, attemptFailed: false));
    final asked = await _ask();
    _inUse = asked.all;
    _set(_now.copyWith(language: asked.language));
    await _continueWith(asked.support);
  }

  /// The Text tab shows Golpo's question. From now on it counts as answered
  /// with no until the listener says yes, so a question that is left without an
  /// answer, also by closing the app, never comes back by itself.
  /// A no to the data of [language] while listening is on: it counts for that
  /// language only, and is not asked about again (LOC-613).
  Future<void> declineLanguage(String language) async {
    final current = await future;
    if (!current.on) return;
    await ref.read(listeningDeclinedProvider.notifier).add(language);
  }

  Future<void> questionShown() async {
    final current = await future;
    if (!current.on && !current.unasked) return;
    _set(_now.copyWith(on: false));
    await _store(on: false);
  }

  /// Yes to Golpo's question in the Text tab, for a text in [language]. Goes on
  /// like [turnOn]: the explanation, the system's permission and the question
  /// about language data, as far as they are needed.
  Future<void> turnOnFor(String language) async {
    final current = await future;
    if (current.step != ListeningStep.idle || current.on) return;
    _askedInText = true;
    await ref.read(listeningDeclinedProvider.notifier).forget();
    _set(
      current.copyWith(
        on: false,
        language: language,
        step: ListeningStep.checking,
        attemptFailed: false,
      ),
    );
    final db = await ref.read(libraryDatabaseProvider.future);
    _inUse = {language, ...await linkedTextLanguages(db)};
    await _continueWith(await _recogniser.support(language));
  }

  /// The text was closed while a question of [turnOnFor] was open: no answer.
  void leaveQuestion() {
    if (!ref.mounted) return;
    final current = _now;
    if (current.step == ListeningStep.explaining ||
        current.step == ListeningStep.asking) {
      _set(current.copyWith(step: ListeningStep.idle));
    }
  }

  /// The listener turns the switch off: a running recognition is cancelled,
  /// places already found stay, the last attempts go.
  Future<void> turnOff() async {
    final current = await future;
    if (current.step != ListeningStep.idle || !current.shownOn) return;
    await _store(on: false);
    _set(current.copyWith(on: false, attemptFailed: false));
    ref.read(listeningAttemptLogProvider).clear();
    await _recogniser.cancel();
  }

  /// The answer to Golpo's explanation, before Android puts its own question.
  /// This is the only way to that question. A no leaves the switch as it was,
  /// which is off, or on without the permission it had.
  Future<void> answerExplanation({required bool yes}) async {
    final current = await future;
    if (current.step != ListeningStep.explaining) return;
    if (!yes) return _set(current.copyWith(step: ListeningStep.idle));
    await _prepare(mayAskForMicrophone: true);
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
        await _askForPermission();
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
        _set(current.copyWith(support: support));
        await _askForPermission();
      case SpeechSupport.languageUnsupported:
        // No language of the texts is known to the device: it is a note and
        // the switch goes on, for books in other languages.
        await _switchOn(current.copyWith(support: support));
      case SpeechSupport.permissionRefused ||
          SpeechSupport.deviceUnsupported ||
          SpeechSupport.microphoneRisk:
        _set(current.copyWith(support: support, step: ListeningStep.idle));
    }
  }

  /// On iPhone the system's question explains itself. Android would only ask
  /// whether Golpo may record audio, so Golpo explains first.
  Future<void> _askForPermission() async {
    if (!ref.read(listeningOnAndroidProvider)) return _prepare();
    _set(_now.copyWith(step: ListeningStep.explaining));
  }

  /// The system asks for its permission and loads the language data; only
  /// called after the listener agreed to both. With [mayAskForMicrophone]
  /// Android does the first alone, and the question about the data follows.
  Future<void> _prepare({bool mayAskForMicrophone = false}) async {
    _set(_now.copyWith(step: ListeningStep.loading));
    final support = await _recogniser.prepare(
      _now.language ?? ref.read(listeningLanguageProvider),
      languagesInUse: _inUse,
      mayAskForMicrophone: mayAskForMicrophone,
    );
    final current = _now;
    switch (support) {
      case SpeechSupport.ready:
        await _switchOn(current.copyWith(support: support));
      case SpeechSupport.languageUnsupported:
        // The system has nothing for this language after all: a note, as in
        // [_continueWith].
        await _switchOn(current.copyWith(support: support));
      case SpeechSupport.needsDownload when mayAskForMicrophone:
        _set(current.copyWith(support: support, step: ListeningStep.asking));
      case SpeechSupport.needsDownload when _askedInText:
        // The Text tab asks again when Golpo would listen.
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
    await _store(on: true);
    _set(
      next.copyWith(on: true, step: ListeningStep.idle, attemptFailed: false),
    );
  }
}
