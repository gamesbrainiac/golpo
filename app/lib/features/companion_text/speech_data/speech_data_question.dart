/// The question before speech data is downloaded (follow-the-audio design D2).
library;

import 'dart:async';

import 'package:golpo/features/companion_text/speech_data/speech_data.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_catalog.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_state.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_text.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const speechDataQuestionKey = ValueKey('speech-data-question');
const speechDataYesKey = ValueKey('speech-data-yes');
const speechDataNoKey = ValueKey('speech-data-no');

/// Asks whether [data] may be downloaded, and starts that after a yes. True
/// when the data is there or on its way afterwards. Closing the question in
/// any other way is a no; nothing is downloaded before a yes. [wifiOnly] is
/// "Download over Wi-Fi only".
Future<bool> askForSpeechData(
  BuildContext context,
  SpeechData data, {
  required bool wifiOnly,
}) async {
  if (!data.ask()) return data.state is! SpeechDataAsking;
  var yes = false;
  try {
    yes =
        await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          useRootNavigator: true,
          showDragHandle: true,
          builder: (_) =>
              SpeechDataQuestion(pack: data.pack, wifiOnly: wifiOnly),
        ) ??
        false;
  } finally {
    if (!yes) await data.decline();
  }
  if (yes) await data.agree();
  return yes;
}

/// What the sheet of [askForSpeechData] shows. It closes with the answer.
class SpeechDataQuestion extends StatelessWidget {
  const SpeechDataQuestion({
    required this.pack,
    required this.wifiOnly,
    super.key,
  });

  final SpeechDataPack pack;
  final bool wifiOnly;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    const minimum = Size(120, 48);
    const gap = SizedBox(height: GolpoSpacing.md);
    return SingleChildScrollView(
      key: speechDataQuestionKey,
      padding: const EdgeInsets.fromLTRB(
        GolpoSpacing.xl,
        0,
        GolpoSpacing.xl,
        GolpoSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              speechDataQuestionTitle(pack),
              style: theme.textTheme.titleLarge,
            ),
          ),
          gap,
          const Text(speechDataQuestionWhy),
          gap,
          DecoratedBox(
            decoration: BoxDecoration(
              color: palette.raised,
              borderRadius: BorderRadius.circular(GolpoSpacing.md),
            ),
            child: Padding(
              padding: const EdgeInsets.all(GolpoSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    speechDataQuestionWhat(pack),
                    style: theme.textTheme.titleMedium,
                  ),
                  Text(speechDataHost, style: theme.textTheme.bodySmall),
                  if (wifiOnly) ...[
                    const SizedBox(height: GolpoSpacing.sm),
                    const Text(speechDataQuestionWifi),
                  ],
                ],
              ),
            ),
          ),
          gap,
          const Text(speechDataQuestionPrivacy),
          gap,
          Text(speechDataQuestionRoom(pack)),
          const SizedBox(height: GolpoSpacing.xl),
          Wrap(
            spacing: GolpoSpacing.md,
            runSpacing: GolpoSpacing.sm,
            children: [
              FilledButton(
                key: speechDataYesKey,
                style: FilledButton.styleFrom(minimumSize: minimum),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text(speechDataYes),
              ),
              TextButton(
                key: speechDataNoKey,
                style: TextButton.styleFrom(minimumSize: minimum),
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text(speechDataNo),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
