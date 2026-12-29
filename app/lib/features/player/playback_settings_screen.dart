import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/player/playback_settings_controller.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:golpo/features/player/sleep_timer_text.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// The route of the playback settings, below the Settings tab.
const playbackSettingsRoutePath = 'playback';

/// The route name of the playback settings.
const playbackSettingsRouteName = 'playbackSettings';

/// The full path of the playback settings route.
const playbackSettingsLocation =
    '${AppRoutes.settings}/$playbackSettingsRoutePath';

/// Keys of the screen's parts, for tests.
const playbackSettingsBackKey = ValueKey('playback-settings-back');
const skipBackRowKey = ValueKey('playback-settings-skip-back');
const skipForwardRowKey = ValueKey('playback-settings-skip-forward');
const smartRewindSwitchKey = ValueKey('playback-settings-smart-rewind');
const smartRewindTableKey = ValueKey('playback-settings-rewind-table');
const autoPlaySwitchKey = ValueKey('playback-settings-auto-play');
const bookmarkOnPlaySwitchKey = ValueKey('playback-settings-bookmark-play');
const bookmarkOnSkipSwitchKey = ValueKey('playback-settings-bookmark-skip');
const mixWithOthersSwitchKey = ValueKey('playback-settings-mix');
const volumeBoostSwitchKey = ValueKey('playback-settings-boost');
const sleepFadeSwitchKey = ValueKey('playback-settings-sleep-fade');
const shakeToExtendSwitchKey = ValueKey('playback-settings-shake-extend');
const sleepAutoSwitchKey = ValueKey('playback-settings-sleep-auto');
const sleepAutoStartRowKey = ValueKey('playback-settings-sleep-auto-start');
const sleepAutoEndRowKey = ValueKey('playback-settings-sleep-auto-end');
const sleepAutoDurationRowKey = ValueKey(
  'playback-settings-sleep-auto-duration',
);
const sleepAutoDurationFieldKey = ValueKey(
  'playback-settings-sleep-auto-duration-field',
);
const sleepAutoDurationErrorKey = ValueKey(
  'playback-settings-sleep-auto-duration-error',
);
const sleepAutoDurationOkKey = ValueKey(
  'playback-settings-sleep-auto-duration-ok',
);

/// The key of the choice of [seconds] in a skip interval picker.
ValueKey<String> skipOptionKey(int seconds) =>
    ValueKey('playback-settings-skip-option-$seconds');

/// Key of the row of the smart rewind table at [index].
ValueKey<String> smartRewindStepKey(int index) =>
    ValueKey('playback-settings-rewind-step-$index');

/// Smallest target on Android (the stricter of 44 pt and 48 dp).
const double _minTarget = 48;

/// Key of the Settings tab row that opens the playback settings.
const playbackSettingsRowKey = ValueKey('playback-settings-row');

/// The Settings tab section that leads to the playback settings.
class PlaybackSettingsSection extends StatelessWidget {
  const PlaybackSettingsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Semantics(
            header: true,
            child: Text('Playback', style: theme.textTheme.titleMedium),
          ),
        ),
        Semantics(
          button: true,
          label: 'Playback settings',
          container: true,
          excludeSemantics: true,
          onTap: () => unawaited(context.push(playbackSettingsLocation)),
          child: InkWell(
            key: playbackSettingsRowKey,
            onTap: () => unawaited(context.push(playbackSettingsLocation)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _minTarget),
              child: const Row(
                children: [
                  Expanded(child: Text('Playback settings')),
                  Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The playback settings: skip intervals, smart rewind, auto-play next,
/// mixing with other audio and (Android only) volume boost. Every change is
/// saved and applied at once.
class PlaybackSettingsScreen extends ConsumerWidget {
  const PlaybackSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final values = ref.watch(playbackSettingsProvider).value;
    final boostAvailable = ref
        .watch(playbackCapabilitiesProvider)
        .supportsVolumeBoost;
    final controller = ref.read(playbackSettingsProvider.notifier);
    return PlaceholderScreen(
      title: 'Playback',
      leading: IconButton(
        key: playbackSettingsBackKey,
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back),
        onPressed: () => _back(context),
      ),
      children: [
        Expanded(
          child: values == null
              ? const SizedBox.shrink()
              : CoveredScrollView.box(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _Heading('Skipping'),
                      _ChoiceRow(
                        rowKey: skipBackRowKey,
                        title: 'Skip back',
                        value: values.skipBack,
                        onChosen: controller.setSkipBack,
                      ),
                      _ChoiceRow(
                        rowKey: skipForwardRowKey,
                        title: 'Skip forward',
                        value: values.skipForward,
                        onChosen: controller.setSkipForward,
                      ),
                      const _Heading('Smart rewind'),
                      _SwitchRow(
                        switchKey: smartRewindSwitchKey,
                        title: 'Smart rewind',
                        subtitle: 'Steps back a little when you resume after a pause.',
                        value: values.smartRewind.enabled,
                        onChanged: (on) =>
                            unawaited(controller.setSmartRewind(on: on)),
                      ),
                      _RewindTable(policy: values.smartRewind),
                      const _Heading('Playing'),
                      _SwitchRow(
                        switchKey: autoPlaySwitchKey,
                        title: 'Auto-play next book',
                        subtitle: 'Starts the next book when one ends.',
                        value: values.autoPlayNext,
                        onChanged: (on) =>
                            unawaited(controller.setAutoPlayNext(on: on)),
                      ),
                      _SwitchRow(
                        switchKey: mixWithOthersSwitchKey,
                        title: 'Mix with other audio',
                        subtitle:
                            'Lets other apps keep playing while you listen.',
                        value: values.mixWithOthers,
                        onChanged: (on) =>
                            unawaited(controller.setMixWithOthers(on: on)),
                      ),
                      const _Heading('Bookmarks'),
                      _SwitchRow(
                        switchKey: bookmarkOnPlaySwitchKey,
                        title: 'Bookmark when playback starts',
                        subtitle:
                            'Saves an automatic bookmark where you resume.',
                        value: values.bookmarkOnPlay,
                        onChanged: (on) =>
                            unawaited(controller.setBookmarkOnPlay(on: on)),
                      ),
                      _SwitchRow(
                        switchKey: bookmarkOnSkipSwitchKey,
                        title: 'Bookmark before a long skip',
                        subtitle:
                            'Saves an automatic bookmark before a skip or '
                            'seek of more than the skip interval.',
                        value: values.bookmarkOnSkip,
                        onChanged: (on) =>
                            unawaited(controller.setBookmarkOnSkip(on: on)),
                      ),
                      if (boostAvailable)
                        _SwitchRow(
                          switchKey: volumeBoostSwitchKey,
                          title: 'Volume boost',
                          subtitle:
                              'Raises quiet recordings above the usual '
                              'maximum.',
                          value: values.volumeBoost,
                          onChanged: (on) =>
                              unawaited(controller.setVolumeBoost(on: on)),
                        ),
                      const _Heading('Sleep timer'),
                      _SwitchRow(
                        switchKey: sleepFadeSwitchKey,
                        title: 'Fade out',
                        subtitle:
                            'Lowers the volume over the last 30 seconds '
                            'before the timer pauses playback.',
                        value: values.sleepFadeOut,
                        onChanged: (on) =>
                            unawaited(controller.setSleepFadeOut(on: on)),
                      ),
                      // Hidden while the app has no shake sensor (owner
                      // decision of 2026-12-22); the stored value is kept.
                      if (ref.watch(shakeAvailableProvider))
                        _SwitchRow(
                          switchKey: shakeToExtendSwitchKey,
                          title: 'Shake to extend',
                          subtitle:
                              'Shake the phone in the last minute, or within '
                              '30 seconds after the timer paused playback, to '
                              'keep listening.',
                          value: values.shakeToExtend,
                          onChanged: (on) =>
                              unawaited(controller.setShakeToExtend(on: on)),
                        ),
                      _SwitchRow(
                        switchKey: sleepAutoSwitchKey,
                        title: 'Start timer automatically',
                        subtitle:
                            'Starts a ${values.sleepAutoWindow.duration.inMinutes} '
                            'minute timer when playback starts within the '
                            'times below.',
                        value: values.sleepAutoWindow.enabled,
                        onChanged: (on) => unawaited(
                          controller.setSleepAutoWindow(
                            values.sleepAutoWindow.copyWith(enabled: on),
                          ),
                        ),
                      ),
                      _TimeRow(
                        rowKey: sleepAutoStartRowKey,
                        title: 'From',
                        minute: values.sleepAutoWindow.startMinute,
                        enabled: values.sleepAutoWindow.enabled,
                        onChosen: (m) => controller.setSleepAutoWindow(
                          values.sleepAutoWindow.copyWith(startMinute: m),
                        ),
                      ),
                      _TimeRow(
                        rowKey: sleepAutoEndRowKey,
                        title: 'Until',
                        minute: values.sleepAutoWindow.endMinute,
                        enabled: values.sleepAutoWindow.enabled,
                        onChosen: (m) => controller.setSleepAutoWindow(
                          values.sleepAutoWindow.copyWith(endMinute: m),
                        ),
                      ),
                      _DurationRow(
                        rowKey: sleepAutoDurationRowKey,
                        title: 'Timer length',
                        minutes: values.sleepAutoWindow.duration.inMinutes,
                        enabled: values.sleepAutoWindow.enabled,
                        onChosen: (m) => controller.setSleepAutoWindow(
                          values.sleepAutoWindow.copyWith(
                            duration: Duration(minutes: m),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  void _back(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.settings);
    }
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: Semantics(
        header: true,
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      ),
    );
  }
}

/// "15 seconds", "1 second".
String secondsText(Duration d) {
  final n = d.inSeconds;
  return n == 1 ? '1 second' : '$n seconds';
}

/// A length for the step table: "10 seconds", "1 minute", "1 hour".
String _lengthText(Duration d) {
  String unit(int n, String one) => n == 1 ? '1 $one' : '$n ${one}s';
  if (d.inHours >= 1 && d.inMinutes % 60 == 0 && d.inSeconds % 60 == 0) {
    return unit(d.inHours, 'hour');
  }
  if (d.inMinutes >= 1 && d.inSeconds % 60 == 0) {
    return unit(d.inMinutes, 'minute');
  }
  return unit(d.inSeconds, 'second');
}

String _rewindText(Duration d) =>
    d == Duration.zero ? 'No rewind' : _lengthText(d);

/// A row that shows a value and lets the user choose another from the
/// allowed skip intervals.
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.rowKey,
    required this.title,
    required this.value,
    required this.onChosen,
  });

  final Key rowKey;
  final String title;
  final Duration value;
  final Future<void> Function(Duration) onChosen;

  Future<void> _open(BuildContext context) async {
    final chosen = await showDialog<int>(
      context: context,
      builder: (_) => _SkipPicker(title: title, current: value),
    );
    if (chosen != null) await onChosen(Duration(seconds: chosen));
  }

  @override
  Widget build(BuildContext context) {
    final shown = secondsText(value);
    return Semantics(
      key: rowKey,
      button: true,
      label: '$title, $shown',
      container: true,
      excludeSemantics: true,
      onTap: () => unawaited(_open(context)),
      child: InkWell(
        onTap: () => unawaited(_open(context)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _minTarget),
          child: Row(
            children: [
              Expanded(child: Text(title)),
              const SizedBox(width: 8),
              Flexible(child: Text(shown, textAlign: TextAlign.end)),
              const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
      ),
    );
  }
}

/// A row that shows a time of day and opens the platform time picker;
/// dimmed and inert while [enabled] is false.
class _TimeRow extends StatelessWidget {
  const _TimeRow({
    required this.rowKey,
    required this.title,
    required this.minute,
    required this.enabled,
    required this.onChosen,
  });

  final Key rowKey;
  final String title;
  final int minute;
  final bool enabled;
  final Future<void> Function(int minute) onChosen;

  Future<void> _open(BuildContext context) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
    );
    if (picked != null) await onChosen(picked.hour * 60 + picked.minute);
  }

  @override
  Widget build(BuildContext context) {
    final shown = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay(hour: minute ~/ 60, minute: minute % 60));
    final open = enabled ? () => unawaited(_open(context)) : null;
    return Semantics(
      key: rowKey,
      button: true,
      enabled: enabled,
      label: '$title, $shown',
      container: true,
      excludeSemantics: true,
      onTap: open,
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: InkWell(
          onTap: open,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _minTarget),
            child: Row(
              children: [
                Expanded(child: Text(title)),
                const SizedBox(width: 8),
                Flexible(child: Text(shown, textAlign: TextAlign.end)),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A row that shows the auto-start timer length and opens a minutes entry
/// with the sleep timer sheet's limits and messages; dimmed and inert while
/// [enabled] is false.
class _DurationRow extends StatelessWidget {
  const _DurationRow({
    required this.rowKey,
    required this.title,
    required this.minutes,
    required this.enabled,
    required this.onChosen,
  });

  final Key rowKey;
  final String title;
  final int minutes;
  final bool enabled;
  final Future<void> Function(int minutes) onChosen;

  Future<void> _open(BuildContext context) async {
    final chosen = await showDialog<int>(
      context: context,
      builder: (_) => _DurationDialog(title: title, current: minutes),
    );
    if (chosen != null) await onChosen(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final shown = minutes == 1 ? '1 minute' : '$minutes minutes';
    final open = enabled ? () => unawaited(_open(context)) : null;
    return Semantics(
      key: rowKey,
      button: true,
      enabled: enabled,
      label: '$title, $shown',
      container: true,
      excludeSemantics: true,
      onTap: open,
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: InkWell(
          onTap: open,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _minTarget),
            child: Row(
              children: [
                Expanded(child: Text(title)),
                const SizedBox(width: 8),
                Flexible(child: Text(shown, textAlign: TextAlign.end)),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The minutes entry: whole minutes from 1 to 720, refused with the sleep
/// timer's own messages.
class _DurationDialog extends StatefulWidget {
  const _DurationDialog({required this.title, required this.current});

  final String title;
  final int current;

  @override
  State<_DurationDialog> createState() => _DurationDialogState();
}

class _DurationDialogState extends State<_DurationDialog> {
  late final TextEditingController _text = TextEditingController(
    text: '${widget.current}',
  );
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final minutes = int.tryParse(_text.text.trim());
    if (minutes == null) {
      setState(() => _error = sleepCustomNotANumber);
      return;
    }
    try {
      SleepTimer.validateCustom(minutes);
    } on SleepTimerException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    Navigator.of(context).pop(minutes);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: sleepAutoDurationFieldKey,
              controller: _text,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              textInputAction: TextInputAction.done,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                labelText: sleepCustomFieldLabel,
                helperText: sleepCustomFieldHelper,
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(_error!, key: sleepAutoDurationErrorKey),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: sleepAutoDurationOkKey,
          onPressed: _submit,
          child: const Text('OK'),
        ),
      ],
    );
  }
}

/// The dialog that lists the allowed skip intervals.
class _SkipPicker extends StatelessWidget {
  const _SkipPicker({required this.title, required this.current});

  final String title;
  final Duration current;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(title),
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final seconds in allowedSkipSeconds)
              Semantics(
                key: skipOptionKey(seconds),
                button: true,
                inMutuallyExclusiveGroup: true,
                selected: seconds == current.inSeconds,
                label: secondsText(Duration(seconds: seconds)),
                excludeSemantics: true,
                onTap: () => Navigator.of(context).pop(seconds),
                child: InkWell(
                  onTap: () => Navigator.of(context).pop(seconds),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: _minTarget),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              secondsText(Duration(seconds: seconds)),
                            ),
                          ),
                          if (seconds == current.inSeconds)
                            const Icon(Icons.check),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A labelled switch: one node that reads its title and state ("Auto-play
/// next book, on" is the title and the switch state) and toggles on a tap
/// anywhere on the row.
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.switchKey,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final Key switchKey;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Semantics(
      key: switchKey,
      container: true,
      toggled: value,
      label: title,
      hint: subtitle,
      excludeSemantics: true,
      onTap: () => onChanged(!value),
      child: InkWell(
        onTap: () => onChanged(!value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _minTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ExcludeSemantics(
                  child: Switch(value: value, onChanged: onChanged),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The smart rewind step table, read only: the pause lengths and the
/// rewind of each step, then the amount beyond the last step.
class _RewindTable extends StatelessWidget {
  const _RewindTable({required this.policy});

  final SmartRewindPolicy policy;

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String)>[
      for (final step in policy.steps)
        ('Paused under ${_lengthText(step.under)}', _rewindText(step.rewind)),
      if (policy.steps.isNotEmpty)
        ('Paused longer', _rewindText(policy.beyond))
      else
        ('Any pause', _rewindText(policy.beyond)),
    ];
    return Column(
      key: smartRewindTableKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++)
          Semantics(
            key: smartRewindStepKey(i),
            container: true,
            label: '${rows[i].$1}: ${rows[i].$2.toLowerCase()}',
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _minTarget),
              child: Row(
                children: [
                  Expanded(child: Text(rows[i].$1)),
                  const SizedBox(width: 8),
                  Flexible(child: Text(rows[i].$2, textAlign: TextAlign.end)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
