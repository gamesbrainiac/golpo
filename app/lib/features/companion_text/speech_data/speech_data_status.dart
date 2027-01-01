/// The state of the speech data of a language, with the one thing to do about
/// it. Task 3.2 of follow-the-audio puts it into Settings and the Text tab.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_catalog.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_providers.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_question.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_state.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_text.dart';
import 'package:golpo/features/downloads/network_settings_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const speechDataStatusKey = ValueKey('speech-data-status');
const speechDataButtonKey = ValueKey('speech-data-button');
const speechDataProgressKey = ValueKey('speech-data-progress');
const speechLanguageNoticeKey = ValueKey('speech-language-notice');

/// Opens the question for the speech data of [language] (a
/// `SpeechDataPack.language`) over [context]. See [askForSpeechData].
Future<bool> askForSpeechDataOf(
  BuildContext context,
  WidgetRef ref,
  String language,
) async {
  final data = await ref.read(speechDataProvider(language).future);
  final settings = await ref.read(downloadNetworkSettingsProvider.future);
  if (!context.mounted) return false;
  return askForSpeechData(context, data, wifiOnly: settings.wifiOnly);
}

/// The speech data of [pack]: its state, and "Download", "Cancel", "Try
/// again" or "Remove". Empty until the state is known.
class SpeechDataStatus extends ConsumerWidget {
  const SpeechDataStatus({required this.pack, super.key});

  final SpeechDataPack pack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(speechDataStateProvider(pack.language)).value;
    if (state == null) return const SizedBox.shrink();
    Future<void> act(Future<void> Function(SpeechData data) action) async =>
        action(await ref.read(speechDataProvider(pack.language).future));
    return SpeechDataStatusView(
      pack: pack,
      state: state,
      onDownload: () =>
          unawaited(askForSpeechDataOf(context, ref, pack.language)),
      onTryAgain: () => unawaited(act((data) => data.agree())),
      onCancel: () => unawaited(act((data) => data.cancel())),
      onRemove: () => unawaited(act((data) => data.remove())),
    );
  }
}

/// What [SpeechDataStatus] shows for one [state].
class SpeechDataStatusView extends StatelessWidget {
  const SpeechDataStatusView({
    required this.pack,
    required this.state,
    required this.onDownload,
    required this.onTryAgain,
    required this.onCancel,
    required this.onRemove,
    super.key,
  });

  final SpeechDataPack pack;
  final SpeechDataState state;
  final VoidCallback onDownload;
  final VoidCallback onTryAgain;
  final VoidCallback onCancel;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, action) = switch (state) {
      SpeechDataMissing() || SpeechDataAsking() => (speechDataYes, onDownload),
      SpeechDataWaiting() ||
      SpeechDataLoading() => (speechDataCancel, onCancel),
      SpeechDataReady() => (speechDataRemove, onRemove),
      SpeechDataFailed(reason: SpeechDataFailure.notDeleted) => (
        speechDataTryAgain,
        onRemove,
      ),
      SpeechDataFailed() => (speechDataTryAgain, onTryAgain),
    };
    return Column(
      key: speechDataStatusKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(speechDataTitle(pack)),
        const SizedBox(height: GolpoSpacing.xs),
        // Each step is said once; the megabytes are for the eye.
        Semantics(
          container: true,
          liveRegion: state is! SpeechDataLoading,
          child: Text(
            speechDataStateText(state, pack),
            style: theme.textTheme.bodySmall,
          ),
        ),
        if (state case SpeechDataLoading(:final fraction, :final preparing))
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.sm),
            child: LinearProgressIndicator(
              key: speechDataProgressKey,
              value: preparing ? null : fraction,
              semanticsLabel: speechDataProgressLabel,
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            key: speechDataButtonKey,
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: action,
            child: Text(
              label,
              semanticsLabel: speechDataButtonLabel(label, pack),
            ),
          ),
        ),
      ],
    );
  }
}

/// In place of the offer, for a text in a language without speech data. Shows
/// nothing for a language that has some.
class SpeechLanguageNotice extends StatelessWidget {
  const SpeechLanguageNotice({required this.language, super.key});

  final SpeechLanguage language;

  @override
  Widget build(BuildContext context) {
    final notice = speechLanguageNotice(language);
    if (notice == null) return const SizedBox.shrink();
    return Text(
      notice,
      key: speechLanguageNoticeKey,
      style: Theme.of(context).textTheme.bodyMedium,
    );
  }
}
