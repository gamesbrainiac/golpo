import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/player_sheet.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:golpo/features/player/sleep_timer_text.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the preset button for [minutes], for tests.
ValueKey<String> sleepPresetKey(int minutes) =>
    ValueKey('sleep-preset-$minutes');

/// Key of the "End of chapter" button.
const sleepEndOfChapterKey = ValueKey('sleep-end-of-chapter');

/// Key of the custom minutes field.
const sleepCustomFieldKey = ValueKey('sleep-custom-field');

/// Key of the button that starts the custom duration.
const sleepCustomStartKey = ValueKey('sleep-custom-start');

/// Key of the message under the custom field (a refused value).
const sleepErrorKey = ValueKey('sleep-error');

/// Key of the time left shown in the sheet while a timer runs.
const sleepRemainingKey = ValueKey('sleep-remaining');

/// Key of the extend button.
const sleepExtendKey = ValueKey('sleep-extend');

/// Key of the cancel button.
const sleepCancelKey = ValueKey('sleep-cancel');

/// Smallest comfortable touch target.
const double _minTarget = 44;

/// Opens the sleep timer as a modal bottom sheet.
///
/// A preset, a custom number of minutes or "End of chapter" starts the timer
/// and closes the sheet. While a timer runs the sheet shows the time left,
/// "Extend" (in the last minute and while the timer can still be resumed) and
/// "Cancel timer".
Future<void> showSleepTimerSheet(BuildContext context) {
  return showPlayerSheet(context, builder: (_) => const SleepTimerSheet());
}

/// The content of the sleep timer sheet.
class SleepTimerSheet extends ConsumerStatefulWidget {
  const SleepTimerSheet({super.key});

  @override
  ConsumerState<SleepTimerSheet> createState() => _SleepTimerSheetState();
}

class _SleepTimerSheetState extends ConsumerState<SleepTimerSheet> {
  final TextEditingController _custom = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  /// Runs [start] on the timer; closes the sheet and says [notice] when it
  /// starts, or shows why it did not.
  Future<void> _start(
    void Function(SleepTimer timer) start,
    String notice,
  ) async {
    final timer = await ref.read(sleepTimerProvider.future);
    if (!mounted) return;
    final say = announcerFor(context);
    final navigator = Navigator.of(context);
    try {
      start(timer);
    } on SleepTimerException catch (e) {
      setState(() => _error = sleepErrorText(e));
      return;
    }
    say(notice);
    navigator.pop();
  }

  void _startCustom() {
    final minutes = int.tryParse(_custom.text.trim());
    if (minutes == null) {
      setState(() => _error = sleepCustomNotANumber);
      return;
    }
    unawaited(
      _start(
        (t) => t.startCustom(minutes),
        'Sleep timer set for $minutes minutes',
      ),
    );
  }

  Future<void> _extend() async {
    final timer = await ref.read(sleepTimerProvider.future);
    if (await timer.extend()) {
      if (mounted) announcerFor(context)(sleepExtendedNotice);
    }
  }

  Future<void> _cancel() async {
    final timer = await ref.read(sleepTimerProvider.future);
    if (!mounted) return;
    final say = announcerFor(context);
    final navigator = Navigator.of(context);
    timer.cancel();
    say(sleepCancelledNotice);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final state = ref.watch(sleepTimerStateProvider).value;
    final active = state != null && state.status != SleepTimerStatus.idle;
    final canExtend =
        state != null &&
        sleepCanExtend(state, ref.read(playbackClockProvider).now());

    final scroll = SingleChildScrollView(
      padding: const EdgeInsets.symmetric(
        horizontal: GolpoSpacing.screenPadding,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(sleepSheetTitle, style: theme.textTheme.titleLarge),
          ),
          const SizedBox(height: GolpoSpacing.lg),
          if (active) ...[
            Center(
              child: state.isRunning
                  ? Semantics(
                      label: sleepControlLabel(state),
                      excludeSemantics: true,
                      child: Text(
                        sleepRemainingText(state),
                        key: sleepRemainingKey,
                        style: theme.textTheme.displaySmall?.copyWith(
                          color: palette.accent,
                        ),
                      ),
                    )
                  : const Text(sleepEndedLine, key: sleepRemainingKey),
            ),
            const SizedBox(height: GolpoSpacing.lg),
          ],
          Wrap(
            spacing: GolpoSpacing.md,
            runSpacing: GolpoSpacing.md,
            children: [
              for (final minutes in sleepTimerPresetMinutes)
                _SheetButton(
                  buttonKey: sleepPresetKey(minutes),
                  label: sleepPresetLabel(minutes),
                  onPressed: () => unawaited(
                    _start(
                      (t) => t.startPreset(minutes),
                      'Sleep timer set for $minutes minutes',
                    ),
                  ),
                ),
              _SheetButton(
                buttonKey: sleepEndOfChapterKey,
                label: sleepEndOfChapterLabel,
                onPressed: () => unawaited(
                  _start(
                    (t) => t.startEndOfChapter(),
                    'Sleep timer set to the end of the chapter',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: GolpoSpacing.lg),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: sleepCustomFieldKey,
                  controller: _custom,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textInputAction: TextInputAction.done,
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                  onSubmitted: (_) => _startCustom(),
                  decoration: const InputDecoration(
                    labelText: sleepCustomFieldLabel,
                    helperText: sleepCustomFieldHelper,
                  ),
                ),
              ),
              const SizedBox(width: GolpoSpacing.md),
              _SheetButton(
                buttonKey: sleepCustomStartKey,
                label: sleepCustomStartLabel,
                filled: true,
                onPressed: _startCustom,
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: GolpoSpacing.sm),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  key: sleepErrorKey,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: palette.danger,
                  ),
                ),
              ),
            ),
          const SizedBox(height: GolpoSpacing.screenPadding),
        ],
      ),
    );
    // Extend and Cancel stay below the scrolling presets: the primary actions
    // of a running timer must not scroll away in a short landscape window.
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: scroll),
        if (active)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              GolpoSpacing.screenPadding,
              GolpoSpacing.sm,
              GolpoSpacing.screenPadding,
              GolpoSpacing.sm,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Wrap(
                spacing: GolpoSpacing.md,
                runSpacing: GolpoSpacing.md,
                children: [
                  if (canExtend)
                    _SheetButton(
                      buttonKey: sleepExtendKey,
                      label: sleepExtendLabel,
                      filled: true,
                      onPressed: () => unawaited(_extend()),
                    ),
                  _SheetButton(
                    buttonKey: sleepCancelKey,
                    label: sleepCancelLabel,
                    onPressed: () => unawaited(_cancel()),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _SheetButton extends StatelessWidget {
  const _SheetButton({
    required this.buttonKey,
    required this.label,
    required this.onPressed,
    this.filled = false,
  });

  final Key buttonKey;
  final String label;
  final bool filled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final child = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _minTarget, minWidth: 64),
      child: Center(widthFactor: 1, child: Text(label)),
    );
    return filled
        ? FilledButton(key: buttonKey, onPressed: onPressed, child: child)
        : OutlinedButton(key: buttonKey, onPressed: onPressed, child: child);
  }
}
