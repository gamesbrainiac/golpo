import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/audio_output/cast_session_providers.dart';
import 'package:golpo/features/audio_output/output_presentation.dart';
import 'package:golpo/features/audio_output/play_on_providers.dart';
import 'package:golpo/platform/audio/route_picker_view.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the row for the current output, for tests.
const playOnCurrentKey = ValueKey('play-on-current');

/// Key of the landscape side panel, for tests.
const playOnPanelKey = ValueKey('play-on-panel');

/// Key of the scrolling list of rows, for tests.
const playOnListKey = ValueKey('play-on-list');

/// Key of the volume slider, for tests.
const playOnVolumeKey = ValueKey('play-on-volume');

/// Key of the inline message under the rows, for tests.
const playOnMessageKey = ValueKey('play-on-message');

/// Key of the note that boost is unavailable on a Cast speaker, for tests.
const playOnBoostNoteKey = ValueKey('play-on-boost-note');

/// Keys of the error of a speaker that could not be used, and of its
/// buttons, for tests.
const playOnFailureKey = ValueKey('play-on-failure');
const playOnRetryKey = ValueKey('play-on-retry');
const playOnTakeOverKey = ValueKey('play-on-take-over');
const playOnCancelKey = ValueKey('play-on-cancel');

/// Key of the line shown while a speaker is connected to, for tests.
const playOnConnectingKey = ValueKey('play-on-connecting');

/// Key of the Nearby devices explanation (Allow, Not now), for tests.
const playOnNearbyExplainKey = ValueKey('play-on-nearby-explain');

/// Key of the Allow button of the explanation, for tests.
const playOnNearbyAllowKey = ValueKey('play-on-nearby-allow');

/// Key of the Not now button of the explanation, for tests.
const playOnNearbyNotNowKey = ValueKey('play-on-nearby-not-now');

/// Key of the quiet line that offers to allow Nearby devices later, for tests.
const playOnNearbyLaterKey = ValueKey('play-on-nearby-later');

/// Key of the line that sends to the system settings, for tests.
const playOnNearbySettingsKey = ValueKey('play-on-nearby-settings');

/// The one-line reason shown before the system prompt.
const playOnNearbyReason =
    'Allow Nearby devices so Golpo can show your Bluetooth headphones by '
    'name and switch to them in one tap.';

/// Key of the iOS "AirPlay and Bluetooth" button, for tests.
const playOnSystemPickerKey = ValueKey('play-on-system-picker');

/// Key of the row for the choice [id] (`local:...` or `remote:...`).
ValueKey<String> playOnRowKey(String id) => ValueKey('play-on-row:$id');

/// What the Output control says it does, for its tooltip and screen-reader
/// hint (every Output control uses these two).
const outputControlHint = 'Opens the output list';

/// Widest the picker's side panel is in landscape. It is also at most half
/// the window, on the side of the cover, so the player's controls column
/// stays uncovered beside it.
const double playOnLandscapeMaxWidth = 440;

/// The smallest touch target of a picker control: the spec's 44 points, and
/// 48 dp on Android (Android's own minimum, the larger figure applies there).
double playOnTargetSize(BuildContext context) =>
    Theme.of(context).platform == TargetPlatform.android
    ? math.max(GolpoSizes.minTapTarget, 48)
    : GolpoSizes.minTapTarget;

/// The single seam of the Output controls (full player, landscape player,
/// mini player): they all call this to open the "Play on" picker. In
/// portrait it is a bottom sheet; in landscape a side panel over the cover
/// half of the window (full height, the list scrolling, the volume control
/// pinned), so the transport controls are not covered.
Future<void> showPlayOnPicker(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  if (size.width <= size.height) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => const PlayOnSheet(),
    );
  }
  final width = math.min(playOnLandscapeMaxWidth, size.width / 2 - 16);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (context, _, _) {
      final theme = Theme.of(context);
      return SafeArea(
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: SizedBox(
            key: playOnPanelKey,
            width: width,
            child: Material(
              color: theme.colorScheme.surfaceContainerLow,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(GolpoRadii.lg)),
              ),
              clipBehavior: Clip.antiAlias,
              child: const Padding(
                padding: EdgeInsets.only(top: GolpoSpacing.md),
                child: PlayOnSheet(),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, _, child) => SlideTransition(
      position: Tween(
        begin: const Offset(-1, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
      child: child,
    ),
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

/// What a screen reader says for a row: name, kind and state, as in
/// "AirPods Pro, Bluetooth, selected". The kind is not repeated when it is
/// the name ("Bluetooth, selected"). Built from the [OutputChoice] only, so
/// every kind of output (Cast and AirPlay rows too) reads the same way.
String playOnRowLabel(OutputChoice choice) {
  final name = playOnRowName(choice);
  final kind = outputKindName(choice.kind);
  return [
    name,
    if (name != kind) kind,
    if (choice.isCurrent) 'selected',
  ].join(', ');
}

/// The "Play on" sheet: the outputs of the coordinator as rows (live), the
/// current one marked, the system volume and, on iOS, the system picker.
class PlayOnSheet extends ConsumerStatefulWidget {
  const PlayOnSheet({super.key});

  @override
  ConsumerState<PlayOnSheet> createState() => _PlayOnSheetState();
}

class _PlayOnSheetState extends ConsumerState<PlayOnSheet>
    with WidgetsBindingObserver {
  String? _message;
  double? _volume;
  bool _volumeAvailable = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadVolume());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the system settings: the permission may have been allowed.
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(nearbyDevicesProvider.notifier).recheck());
    }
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
    final session = ref.read(remotePlaybackSessionProvider);
    if (session != null && session.state.isRemote) {
      unawaited(session.setVolume(value));
      return;
    }
    setState(() => _volume = value);
    unawaited(ref.read(systemVolumePortProvider)?.setVolume(value));
  }

  Future<void> _choose(OutputChoice choice) async {
    if (choice.isCurrent) return;
    setState(() => _message = null);
    final coordinator = await ref.read(outputCoordinatorProvider.future);
    final outcome = await coordinator.select(choice.id);
    if (!mounted) return;
    switch (outcome) {
      case OutputSwitchOutcome.moved:
        // The row is marked current by the coordinator's next update.
        setState(() => _message = null);
      case OutputSwitchOutcome.systemSwitcherOpened:
        Navigator.of(context).pop();
      case OutputSwitchOutcome.failed
          when choice.isRemote &&
              ref.read(remotePlaybackSessionProvider) != null:
        // The session says why, with the ways forward.
        break;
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
    final session = ref.watch(remotePlaybackSessionProvider);
    final cast = ref.watch(remoteSessionStateProvider);
    final failure = cast.failure;
    final boostNote = ref.watch(boostNoteProvider);
    final ios = ref.watch(outputPlatformProvider) == OutputPlatform.ios;
    final nearby = ios
        ? NearbyPrompt.none
        : ref.watch(nearbyDevicesProvider).value ?? NearbyPrompt.none;
    final nearbyController = ref.read(nearbyDevicesProvider.notifier);
    // The header and the volume control stay in place; only the list in
    // between scrolls, so many outputs, large text or a short landscape
    // window never push the volume control out of sight.
    return Padding(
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
                RoutePickerButton(
                  native: ref.watch(routePickerViewBuilderProvider),
                  button: OutlinedButton.icon(
                    key: playOnSystemPickerKey,
                    style: OutlinedButton.styleFrom(
                      minimumSize: Size.square(playOnTargetSize(context)),
                    ),
                    onPressed: _openSystemPicker,
                    icon: const Icon(Icons.airplay),
                    label: const Text('AirPlay and Bluetooth'),
                  ),
                ),
            ],
          ),
          const SizedBox(height: GolpoSpacing.md),
          Flexible(
            child: SingleChildScrollView(
              key: playOnListKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (nearby == NearbyPrompt.explain)
                    _NearbyExplanation(
                      palette: palette,
                      onAllow: () => unawaited(nearbyController.allow()),
                      onNotNow: () => unawaited(nearbyController.notNow()),
                    ),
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
                  if (cast.phase == RemoteSessionPhase.connecting)
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        key: playOnConnectingKey,
                        padding: const EdgeInsets.symmetric(
                          vertical: GolpoSpacing.md,
                        ),
                        child: Text(
                          'Connecting to ${cast.device?.name}…',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  if (failure != null && session != null)
                    _FailurePanel(
                      failure: failure,
                      session: session,
                      palette: palette,
                    ),
                  if (boostNote != null)
                    Padding(
                      key: playOnBoostNoteKey,
                      padding: const EdgeInsets.symmetric(
                        vertical: GolpoSpacing.md,
                      ),
                      child: Text(
                        boostNote,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                  if (_message != null)
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        key: playOnMessageKey,
                        padding: const EdgeInsets.symmetric(
                          vertical: GolpoSpacing.md,
                        ),
                        child: Text(
                          _message!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  if (nearby == NearbyPrompt.offerLater)
                    _NearbyLine(
                      key: playOnNearbyLaterKey,
                      palette: palette,
                      text: 'Switching opens the system list.',
                      action: 'Allow Nearby devices',
                      onPressed: () => unawaited(nearbyController.allow()),
                    ),
                  if (nearby == NearbyPrompt.openSettings)
                    _NearbyLine(
                      key: playOnNearbySettingsKey,
                      palette: palette,
                      text:
                          'Nearby devices is off for Golpo. You can allow it in the '
                          'system settings.',
                      action: 'Open settings',
                      onPressed: () =>
                          unawaited(nearbyController.openSettings()),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: GolpoSpacing.md),
          _VolumeRow(
            palette: palette,
            volume: cast.isRemote ? cast.volume : _volume,
            available: cast.isRemote || _volumeAvailable,
            onChanged: _setVolume,
          ),
          const SizedBox(height: GolpoSpacing.lg),
        ],
      ),
    );
  }
}

/// Why a speaker could not be used, with the ways forward: Retry or Take
/// over, where they can help, and Cancel. The book plays on where it was.
class _FailurePanel extends StatelessWidget {
  const _FailurePanel({
    required this.failure,
    required this.session,
    required this.palette,
  });

  final RemoteStartFailure failure;
  final RemotePlaybackSession session;
  final GolpoPalette palette;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final target = Size.square(playOnTargetSize(context));
    return Padding(
      key: playOnFailureKey,
      padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              failure.message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: palette.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: GolpoSpacing.sm),
          Wrap(
            spacing: GolpoSpacing.sm,
            children: [
              if (failure.canRetry)
                FilledButton(
                  key: playOnRetryKey,
                  style: FilledButton.styleFrom(minimumSize: target),
                  onPressed: () => unawaited(session.retry()),
                  child: const Text('Retry'),
                ),
              if (failure.canTakeOver)
                FilledButton(
                  key: playOnTakeOverKey,
                  style: FilledButton.styleFrom(minimumSize: target),
                  onPressed: () => unawaited(session.takeOver()),
                  child: const Text('Take over'),
                ),
              TextButton(
                key: playOnCancelKey,
                style: TextButton.styleFrom(minimumSize: target),
                onPressed: session.dismissFailure,
                child: const Text('Cancel'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The one-line reason with Allow and Not now, shown before the system prompt.
class _NearbyExplanation extends StatelessWidget {
  const _NearbyExplanation({
    required this.palette,
    required this.onAllow,
    required this.onNotNow,
  });

  final GolpoPalette palette;
  final VoidCallback onAllow;
  final VoidCallback onNotNow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      key: playOnNearbyExplainKey,
      container: true,
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: GolpoSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              playOnNearbyReason,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: palette.textSecondary,
              ),
            ),
            const SizedBox(height: GolpoSpacing.sm),
            Wrap(
              spacing: GolpoSpacing.sm,
              children: [
                FilledButton(
                  key: playOnNearbyAllowKey,
                  style: FilledButton.styleFrom(
                    minimumSize: Size.square(playOnTargetSize(context)),
                  ),
                  onPressed: onAllow,
                  child: const Text('Allow'),
                ),
                TextButton(
                  key: playOnNearbyNotNowKey,
                  style: TextButton.styleFrom(
                    minimumSize: Size.square(playOnTargetSize(context)),
                  ),
                  onPressed: onNotNow,
                  child: const Text('Not now'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A quiet line under the rows with one action (allow later, or open the
/// system settings).
class _NearbyLine extends StatelessWidget {
  const _NearbyLine({
    required this.palette,
    required this.text,
    required this.action,
    required this.onPressed,
    super.key,
  });

  final GolpoPalette palette;
  final String text;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: GolpoSpacing.sm),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: GolpoSpacing.sm,
        children: [
          Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: palette.textSecondary,
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: Size.square(playOnTargetSize(context)),
            ),
            onPressed: onPressed,
            child: Text(action),
          ),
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
          constraints: BoxConstraints(minHeight: playOnTargetSize(context)),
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
        constraints: BoxConstraints(minHeight: playOnTargetSize(context)),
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
      constraints: BoxConstraints(minHeight: playOnTargetSize(context)),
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
