import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/audio_output/output_presentation.dart';
import 'package:golpo/features/audio_output/play_on_providers.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the row for the current output, for tests.
const playOnCurrentKey = ValueKey('play-on-current');

/// Key of the volume slider, for tests.
const playOnVolumeKey = ValueKey('play-on-volume');

/// Key of the inline message under the rows, for tests.
const playOnMessageKey = ValueKey('play-on-message');

/// Key of the iOS "AirPlay and Bluetooth" button, for tests.
const playOnSystemPickerKey = ValueKey('play-on-system-picker');

/// Key of the row for the choice [id] (`local:...` or `remote:...`).
ValueKey<String> playOnRowKey(String id) => ValueKey('play-on-row:$id');

/// What the Output control says it does, for its tooltip and screen-reader
/// hint (every Output control uses these two).
const outputControlHint = 'Opens the output list';

/// The single seam of the Output controls (full player, landscape player,
/// mini player): they all call this to open the "Play on" picker.
Future<void> showPlayOnPicker(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => const PlayOnSheet(),
  );
}

/// The name a row shows: "This phone" for the phone, the device name, or its
/// kind when the platform gave no name.
String playOnRowName(OutputChoice choice) {
  final route = choice.route;
  if (route.kind == OutputKind.phoneSpeaker) return 'This phone';
  final name = route.name?.trim();
  return name == null || name.isEmpty ? outputKindName(route.kind) : name;
}

/// What a screen reader says for a row: "AirPods, Bluetooth, current". The
/// kind is not repeated when it is the name ("Bluetooth, current").
String playOnRowLabel(OutputChoice choice) {
  final name = playOnRowName(choice);
  final kind = outputKindName(choice.kind);
  return [
    name,
    if (name != kind) kind,
    if (choice.isCurrent) 'current',
  ].join(', ');
}

/// The "Play on" sheet: the outputs of the coordinator as rows (live), the
/// current one marked, the system volume and, on iOS, the system picker.
class PlayOnSheet extends ConsumerStatefulWidget {
  const PlayOnSheet({super.key});

  @override
  ConsumerState<PlayOnSheet> createState() => _PlayOnSheetState();
}

class _PlayOnSheetState extends ConsumerState<PlayOnSheet> {
  String? _message;
  double? _volume;
  bool _volumeAvailable = true;

  @override
  void initState() {
    super.initState();
    unawaited(_loadVolume());
  }

  Future<void> _loadVolume() async {
    final port = ref.read(systemVolumePortProvider);
    final volume = await port?.current();
    if (!mounted) return;
    setState(() {
      _volume = volume;
      _volumeAvailable = volume != null;
    });
  }

  void _setVolume(double value) {
    setState(() => _volume = value);
    unawaited(ref.read(systemVolumePortProvider)?.setVolume(value));
  }

  Future<void> _choose(OutputChoice choice) async {
    if (choice.isCurrent) return;
    final coordinator = await ref.read(outputCoordinatorProvider.future);
    final outcome = await coordinator.select(choice.id);
    if (!mounted) return;
    switch (outcome) {
      case OutputSwitchOutcome.moved:
        // The row is marked current by the coordinator's next update.
        setState(() => _message = null);
      case OutputSwitchOutcome.systemSwitcherOpened:
        Navigator.of(context).pop();
      case OutputSwitchOutcome.failed:
        setState(
          () => _message =
              "Couldn't switch to ${playOnRowName(choice)}. "
              'The output stays as it was.',
        );
    }
  }

  Future<void> _openSystemPicker() async {
    final opened = await ref.read(systemRoutePickerOpenerProvider)();
    if (!mounted || opened) return;
    setState(
      () => _message =
          'Open Control Centre and tap the AirPlay icon to choose AirPlay '
          'or Bluetooth.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final choices = ref.watch(outputChoicesProvider);
    final ios = ref.watch(outputPlatformProvider) == OutputPlatform.ios;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(
        horizontal: GolpoSpacing.screenPadding,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: GolpoSpacing.lg,
            children: [
              Semantics(
                header: true,
                child: Text('Play on', style: theme.textTheme.titleLarge),
              ),
              if (ios)
                OutlinedButton.icon(
                  key: playOnSystemPickerKey,
                  onPressed: _openSystemPicker,
                  icon: const Icon(Icons.airplay),
                  label: const Text('AirPlay and Bluetooth'),
                ),
            ],
          ),
          const SizedBox(height: GolpoSpacing.md),
          for (final choice in choices.value ?? const <OutputChoice>[])
            _OutputRow(
              choice: choice,
              palette: palette,
              onTap: () => unawaited(_choose(choice)),
            ),
          if (choices.isLoading && choices.value == null)
            const Padding(
              padding: EdgeInsets.all(GolpoSpacing.lg),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_message != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                key: playOnMessageKey,
                padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.md),
                child: Text(
                  _message!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
              ),
            ),
          const SizedBox(height: GolpoSpacing.md),
          _VolumeRow(
            palette: palette,
            volume: _volume,
            available: _volumeAvailable,
            onChanged: _setVolume,
          ),
          const SizedBox(height: GolpoSpacing.lg),
        ],
      ),
    );
  }
}

class _OutputRow extends StatelessWidget {
  const _OutputRow({
    required this.choice,
    required this.palette,
    required this.onTap,
  });

  final OutputChoice choice;
  final GolpoPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = playOnRowName(choice);
    final kind = outputKindName(choice.kind);
    final detail = [if (name != kind) kind, if (choice.isCurrent) 'Current'];
    return Semantics(
      key: choice.isCurrent ? playOnCurrentKey : playOnRowKey(choice.id),
      container: true,
      button: true,
      selected: choice.isCurrent,
      label: playOnRowLabel(choice),
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(GolpoRadii.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: GolpoSizes.minTapTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.sm),
            child: Row(
              children: [
                Icon(
                  outputKindIcon(choice.kind),
                  color: choice.isCurrent ? palette.accent : null,
                ),
                const SizedBox(width: GolpoSpacing.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: theme.textTheme.bodyLarge),
                      if (detail.isNotEmpty)
                        Text(
                          detail.join(' · '),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: choice.isCurrent
                                ? palette.accent
                                : palette.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                if (choice.isCurrent)
                  Icon(Icons.check_circle, color: palette.accent),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VolumeRow extends StatelessWidget {
  const _VolumeRow({
    required this.palette,
    required this.volume,
    required this.available,
    required this.onChanged,
  });

  final GolpoPalette palette;
  final double? volume;
  final bool available;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!available) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: GolpoSizes.minTapTarget),
        child: Row(
          children: [
            const Icon(Icons.volume_up),
            const SizedBox(width: GolpoSpacing.lg),
            Expanded(
              child: Text(
                'Use the volume buttons to change the volume.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: palette.textSecondary,
                ),
              ),
            ),
          ],
        ),
      );
    }
    final value = volume ?? 0;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: GolpoSizes.minTapTarget),
      child: Row(
        children: [
          Icon(value == 0 ? Icons.volume_off : Icons.volume_up),
          Expanded(
            child: Semantics(
              label: 'Volume',
              child: Slider(
                key: playOnVolumeKey,
                value: value.clamp(0.0, 1.0),
                divisions: 20,
                label: '${(value * 100).round()} percent',
                semanticFormatterCallback: (v) =>
                    '${(v * 100).round()} percent',
                onChanged: volume == null ? null : onChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
