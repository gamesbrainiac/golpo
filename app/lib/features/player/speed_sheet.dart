import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/audio_output/cast_session_providers.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/player_sheet.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the speed slider, for tests.
const speedSliderKey = ValueKey('speed-slider');

/// Key of the large speed label at the top of the sheet.
const speedValueKey = ValueKey('speed-value');

/// Key of the line that says a speaker plays at another speed, for tests.
const speedLimitKey = ValueKey('speed-limit');

/// Key of the "Use for this book" button.
const speedUseForBookKey = ValueKey('speed-use-for-book');

/// Key of the "Use for all books" button.
const speedUseForAllKey = ValueKey('speed-use-for-all');

/// Key of the preset button for [speed].
ValueKey<String> speedPresetKey(PlaybackSpeed speed) =>
    ValueKey('speed-preset-${speed.hundredths}');

/// The quick presets, slowest first.
final List<PlaybackSpeed> speedPresets = [
  for (final h in const [75, 100, 125, 150, 175, 200, 250, 300])
    PlaybackSpeed.fromHundredths(h),
];

/// Smallest comfortable touch target.
const double _minTarget = 44;

/// Opens the speed picker as a modal bottom sheet.
///
/// A preset or the 0.05 step slider changes the speed of the playing book at
/// once, as the book's own speed. "Use for this book" keeps it and closes the
/// sheet; "Use for all books" also saves it as the global default (books
/// without their own speed follow it) and closes the sheet.
Future<void> showSpeedSheet(BuildContext context) {
  return showPlayerSheet(context, builder: (_) => const SpeedSheet());
}

/// The content of the speed picker sheet.
class SpeedSheet extends ConsumerStatefulWidget {
  const SpeedSheet({super.key});

  @override
  ConsumerState<SpeedSheet> createState() => _SpeedSheetState();
}

class _SpeedSheetState extends ConsumerState<SpeedSheet> {
  /// The speed just chosen, shown until the engine reports it.
  PlaybackSpeed? _pending;

  void _set(PlaybackEngine? engine, PlaybackSpeed speed) {
    setState(() => _pending = speed);
    if (engine != null) unawaited(engine.setSpeed(speed.value));
  }

  /// Closes the sheet on a choice and says what was chosen: the focused
  /// button goes away with the sheet, so nothing else would tell the user.
  void _close(PlaybackSpeed speed, String scope) {
    announcerFor(context)('Speed ${_spoken(speed)} times, $scope');
    Navigator.of(context).pop();
  }

  Future<void> _useForAll(PlaybackEngine? engine, PlaybackSpeed speed) async {
    _close(speed, 'for all books');
    await engine?.setDefaultSpeed(speed.value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final engine = ref.watch(playbackEngineProvider).value;
    // The state has the speed that is heard; the sheet is about the choice,
    // which a slower speaker does not change.
    final heard = ref.watch(playbackStateProvider).value?.speed ?? 1.0;
    final note = ref.watch(speedNoteProvider);
    final reported = PlaybackSpeed.of(engine?.state.speed ?? heard);
    ref.listen(playbackStateProvider, (_, next) {
      final value = engine?.state.speed ?? next.value?.speed;
      if (value != null && PlaybackSpeed.of(value) == _pending) {
        setState(() => _pending = null);
      }
    });
    final speed = _pending ?? reported;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: GolpoSpacing.screenPadding,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Playback speed',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: GolpoSpacing.lg),
                Center(
                  child: Text(
                    speed.label,
                    key: speedValueKey,
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: palette.accent,
                    ),
                  ),
                ),
                if (note != null)
                  Center(
                    child: Text(
                      'Playing at ${PlaybackSpeed.of(heard).label}. $note',
                      key: speedLimitKey,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: palette.textSecondary,
                      ),
                    ),
                  ),
                Semantics(
                  label: 'Playback speed',
                  child: Slider(
                    key: speedSliderKey,
                    min: PlaybackSpeed.min.value,
                    max: PlaybackSpeed.max.value,
                    divisions:
                        (PlaybackSpeed.max.hundredths -
                            PlaybackSpeed.min.hundredths) ~/
                        PlaybackSpeed.stepHundredths,
                    value: speed.value,
                    label: speed.label,
                    semanticFormatterCallback: (v) =>
                        '${_spoken(PlaybackSpeed.of(v))} times',
                    onChanged: (v) => _set(engine, PlaybackSpeed.of(v)),
                  ),
                ),
                const SizedBox(height: GolpoSpacing.md),
                Wrap(
                  spacing: GolpoSpacing.md,
                  runSpacing: GolpoSpacing.md,
                  children: [
                    for (final preset in speedPresets)
                      _PresetButton(
                        key: speedPresetKey(preset),
                        speed: preset,
                        selected: preset == speed,
                        palette: palette,
                        onTap: () => _set(engine, preset),
                      ),
                  ],
                ),
                const SizedBox(height: GolpoSpacing.lg),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            GolpoSpacing.screenPadding,
            GolpoSpacing.md,
            GolpoSpacing.screenPadding,
            GolpoSpacing.screenPadding,
          ),
          child: Row(
            children: [
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: _minTarget),
                  child: FilledButton(
                    key: speedUseForBookKey,
                    onPressed: () => _close(speed, 'for this book'),
                    child: const Text('Use for this book'),
                  ),
                ),
              ),
              const SizedBox(width: GolpoSpacing.lg),
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: _minTarget),
                  child: OutlinedButton(
                    key: speedUseForAllKey,
                    onPressed: () => unawaited(_useForAll(engine, speed)),
                    child: const Text('Use for all books'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The speed as spoken digits without the sign: "1.25", "2.0".
String _spoken(PlaybackSpeed speed) => speed.label.replaceAll('×', '');

class _PresetButton extends StatelessWidget {
  const _PresetButton({
    super.key,
    required this.speed,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final PlaybackSpeed speed;
  final bool selected;
  final GolpoPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: '${_spoken(speed)} times',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? palette.accent : palette.raised,
        borderRadius: BorderRadius.circular(GolpoSpacing.xl),
        child: InkWell(
          borderRadius: BorderRadius.circular(GolpoSpacing.xl),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: 64,
              minHeight: _minTarget,
            ),
            child: Center(
              widthFactor: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: GolpoSpacing.xxl,
                ),
                child: Text(
                  speed.label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: selected ? palette.onAccent : palette.text,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
