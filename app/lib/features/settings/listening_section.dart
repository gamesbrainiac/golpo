import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/downloads/notifications_off_hint.dart';
import 'package:golpo/features/settings/listening_attempts_screen.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/features/settings/listening_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the parts of the section, for tests.
const listeningSwitchKey = ValueKey('listening-switch');
const listeningStatusKey = ValueKey('listening-status');
const listeningProgressKey = ValueKey('listening-progress');
const listeningDownloadYesKey = ValueKey('listening-download-yes');
const listeningDownloadNoKey = ValueKey('listening-download-no');
const listeningTryAgainKey = ValueKey('listening-try-again');
const listeningOpenSettingsKey = ValueKey('listening-open-settings');
const listeningAllowKey = ValueKey('listening-allow');
const listeningExplanationYesKey = ValueKey('listening-explanation-yes');
const listeningExplanationNoKey = ValueKey('listening-explanation-no');

/// Smallest target: 48, which meets the 44 pt minimum of the spec and
/// Android's 48 dp.
const double _minTarget = 48;

/// The Settings section with the switch "Find the place by listening"
/// (locate-by-listening design D9). It is on unless the listener has turned
/// it off, says what it does in one sentence, and when the device cannot do it, says why and
/// what helps. Shown on iPhone and on Android 13 and later, where the words
/// name the microphone question (design D6).
class ListeningSection extends ConsumerStatefulWidget {
  const ListeningSection({super.key});

  @override
  ConsumerState<ListeningSection> createState() => _ListeningSectionState();
}

class _ListeningSectionState extends ConsumerState<ListeningSection>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(Future.microtask(_recheck));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from the system settings, the permission may have changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_recheck());
  }

  Future<void> _recheck() async {
    if (!mounted || !ref.read(listeningSwitchShownProvider)) return;
    await ref.read(listeningSwitchProvider.notifier).recheck();
  }

  @override
  Widget build(BuildContext context) {
    // Android says a moment later whether there is a switch.
    ref.listen(listeningSwitchShownProvider, (_, shown) {
      if (shown) unawaited(_recheck());
    });
    if (!ref.watch(listeningSwitchShownProvider)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final value = ref.watch(listeningSwitchProvider).value;
    final controller = ref.read(listeningSwitchProvider.notifier);
    final on = value?.shownOn ?? false;
    final language = SearchStrings.languageName(
      value?.language ?? ref.watch(listeningLanguageProvider),
    );
    final android = ref.watch(listeningOnAndroidProvider);
    final message = value == null
        ? null
        : _message(value, language, android: android);
    final sentence = android ? listeningSentenceAndroid : listeningSentence;
    void toggle() => unawaited(on ? controller.turnOff() : controller.turnOn());
    final canChange = value?.canChange ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Semantics(
            header: true,
            child: Text(listeningHeading, style: theme.textTheme.titleMedium),
          ),
        ),
        Semantics(
          key: listeningSwitchKey,
          container: true,
          toggled: on,
          enabled: canChange,
          label: listeningLabel,
          hint: message == null || message == listeningAsksOnce
              ? sentence
              : message,
          excludeSemantics: true,
          onTap: canChange ? toggle : null,
          child: InkWell(
            onTap: canChange ? toggle : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _minTarget),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(listeningTitle),
                        Text(sentence, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ExcludeSemantics(
                    child: Switch(
                      value: on,
                      onChanged: canChange ? (_) => toggle() : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (value != null) _status(context, value, message),
        if (value?.on ?? false) const ListeningAttemptsRow(),
      ],
    );
  }

  /// The text of what is going on or what is wrong; null when nothing.
  String? _message(
    ListeningSwitchState state,
    String? language, {
    required bool android,
  }) => switch (state.step) {
    ListeningStep.checking => listeningChecking,
    ListeningStep.loading => listeningLoading,
    ListeningStep.explaining => listeningExplanation,
    ListeningStep.asking =>
      android
          ? listeningDownloadQuestionAndroid(language)
          : listeningDownloadQuestion(language),
    ListeningStep.idle => switch (state.problem) {
      null => state.unasked ? listeningAsksOnce : null,
      ListeningSwitchProblem.deviceUnsupported =>
        android
            ? listeningDeviceUnsupportedAndroid
            : listeningDeviceUnsupported,
      ListeningSwitchProblem.microphoneRisk => listeningMicrophoneRisk,
      ListeningSwitchProblem.languageUnsupported =>
        listeningLanguageUnsupported(language),
      ListeningSwitchProblem.permissionRefused =>
        android
            ? listeningPermissionRefusedAndroid
            : listeningPermissionRefused,
      ListeningSwitchProblem.permissionLost =>
        android ? listeningPermissionLostAndroid : listeningPermissionLost,
      ListeningSwitchProblem.downloadMissing =>
        android
            ? listeningDownloadMissingAndroid(language)
            : listeningDownloadMissing(language),
    },
  };

  Widget _status(
    BuildContext context,
    ListeningSwitchState state,
    String? message,
  ) {
    if (message == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final controller = ref.read(listeningSwitchProvider.notifier);
    final busy =
        state.step == ListeningStep.checking ||
        state.step == ListeningStep.loading;
    final buttons = <Widget>[
      if (state.step == ListeningStep.explaining) ...[
        _button(
          listeningExplanationYesKey,
          listeningExplanationYes,
          () => unawaited(controller.answerExplanation(yes: true)),
        ),
        _button(
          listeningExplanationNoKey,
          listeningDownloadNo,
          () => unawaited(controller.answerExplanation(yes: false)),
        ),
      ] else if (state.step == ListeningStep.asking) ...[
        _button(
          listeningDownloadYesKey,
          listeningDownloadYes,
          () => unawaited(controller.answerDownload(yes: true)),
        ),
        _button(
          listeningDownloadNoKey,
          listeningDownloadNo,
          () => unawaited(controller.answerDownload(yes: false)),
        ),
      ] else if (state.step == ListeningStep.idle)
        switch (state.problem) {
          ListeningSwitchProblem.downloadMissing => _button(
            listeningTryAgainKey,
            listeningTryAgain,
            () => unawaited(controller.tryAgain()),
          ),
          ListeningSwitchProblem.permissionLost => _button(
            listeningAllowKey,
            listeningAllow,
            () => unawaited(controller.tryAgain()),
          ),
          ListeningSwitchProblem.permissionRefused => _button(
            listeningOpenSettingsKey,
            listeningOpenSettings,
            () => unawaited(
              ref.read(systemSettingsOpenerProvider).openAppSettings(),
            ),
          ),
          _ => const SizedBox.shrink(),
        },
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              message,
              key: listeningStatusKey,
              style: theme.textTheme.bodyMedium,
            ),
          ),
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: LinearProgressIndicator(
                key: listeningProgressKey,
                semanticsLabel: listeningLoadingLabel,
              ),
            ),
          if (buttons.isNotEmpty) Wrap(spacing: 8, children: buttons),
        ],
      ),
    );
  }

  Widget _button(Key key, String label, VoidCallback onPressed) => TextButton(
    key: key,
    style: TextButton.styleFrom(
      minimumSize: const Size(_minTarget, _minTarget),
    ),
    onPressed: onPressed,
    child: Text(label),
  );
}
