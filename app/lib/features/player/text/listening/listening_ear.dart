import 'dart:math' as math;

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:golpo/features/player/text/chrome/follow_indicator.dart'
    show followGoToEstimateLabel;
import 'package:golpo/features/player/text/chrome/state_icon_button.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// The ear in the top row of the Text tab (locate-by-listening task 6.4,
// design D9a, spec "What the Text tab shows").

/// Key of the ear.
const findMyPlaceKey = ValueKey('find-my-place');

/// What the ear shows.
enum EarState {
  /// Grey: no place was found by listening yet.
  none,

  /// It listens, or the system gets ready for it.
  working,

  /// Accent colour: a place was found.
  found,

  /// Error colour: "Find my place" did not find one.
  notFound,

  /// Listening is not possible with this text or on this device.
  unavailable,
}

/// "Find my place" as an icon button.
class ListeningEar extends StatelessWidget {
  const ListeningEar({
    required this.state,
    required this.value,
    required this.onListen,
    required this.onExplain,
    required this.focusNode,
    this.onGoToEstimate,
    super.key = findMyPlaceKey,
  });

  final EarState state;

  /// The state in words.
  final String value;

  /// Null where it cannot listen.
  final VoidCallback? onListen;

  /// Says why no place was found; null when there is nothing to explain.
  final VoidCallback? onExplain;

  /// The screen reader action that brings the text back to the audio without
  /// listening; null where there is no such place.
  final VoidCallback? onGoToEstimate;
  final FocusNode focusNode;

  /// The colour of [state].
  static Color colorOf(EarState state, ColorScheme scheme) => switch (state) {
    EarState.found => scheme.primary,
    EarState.notFound => topRowRed(scheme),
    EarState.none ||
    EarState.working ||
    EarState.unavailable => scheme.onSurfaceVariant,
  };

  @override
  Widget build(BuildContext context) {
    final explain = onExplain;
    final goToEstimate = onListen == null ? null : onGoToEstimate;
    return StateIconButton(
      icon: EarIcon(state),
      color: colorOf(state, Theme.of(context).colorScheme),
      tooltip: '$findMyPlaceLabel: $value',
      label: findMyPlaceLabel,
      value: value,
      hint: goToEstimate == null ? null : findMyPlaceHint,
      focusNode: focusNode,
      onPressed: onListen,
      onExplain: explain,
      actions: {
        const CustomSemanticsAction(label: followGoToEstimateLabel):
            ?goToEstimate,
        if (explain != null && onListen != null)
          const CustomSemanticsAction(label: sayWhyLabel): explain,
      },
    );
  }
}

/// The shape of a state: the bare ear, an ear in a turning ring, one with a
/// check mark, one with a cross, and a crossed-out one.
class EarIcon extends StatelessWidget {
  const EarIcon(this.state, {super.key});

  final EarState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: 28,
      child: switch (state) {
        EarState.none => const Icon(Icons.hearing),
        EarState.unavailable => const Icon(Icons.hearing_disabled),
        EarState.working => const _Listening(),
        EarState.found => _marked(context, Icons.check, scheme.onPrimary),
        EarState.notFound => _marked(context, Icons.close, scheme.onError),
      },
    );
  }

  Widget _marked(BuildContext context, IconData mark, Color ink) => Stack(
    children: [
      const Center(child: Icon(Icons.hearing)),
      Align(
        alignment: AlignmentDirectional.bottomEnd,
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: ListeningEar.colorOf(state, Theme.of(context).colorScheme),
            // Keeps the mark apart from the ear.
            border: Border.all(
              color: Theme.of(context).scaffoldBackgroundColor,
              width: 1.5,
              strokeAlign: BorderSide.strokeAlignOutside,
            ),
          ),
          child: Icon(mark, size: 12, color: ink),
        ),
      ),
    ],
  );
}

/// The ear in a ring that turns; it stands still with reduced motion.
class _Listening extends StatefulWidget {
  const _Listening();

  @override
  State<_Listening> createState() => _ListeningState();
}

class _ListeningState extends State<_Listening>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _turn.stop();
    } else if (!_turn.isAnimating) {
      _turn.repeat();
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      Positioned.fill(
        child: RotationTransition(
          turns: _turn,
          child: CustomPaint(
            painter: _Ring(Theme.of(context).colorScheme.primary),
          ),
        ),
      ),
      const Icon(Icons.hearing, size: 16),
    ],
  );
}

class _Ring extends CustomPainter {
  const _Ring(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawArc(
    (Offset.zero & size).deflate(1.25),
    -math.pi / 2,
    math.pi * 1.5,
    false,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = color,
  );

  @override
  bool shouldRepaint(_Ring old) => old.color != color;
}

/// Tells whether playback went to another place by itself or was moved, by
/// the same measure as `ListeningService`: a place that was found holds while
/// the chapter plays on, and not after a seek or in another chapter.
class PlaybackPlace {
  static const _tolerance = Duration(seconds: 2);

  PlaybackState? _last;
  DateTime? _at;

  /// Takes the next sample, and answers whether the place is another one.
  bool movedTo(PlaybackState? next, DateTime now) {
    final before = _last;
    final passed = now.difference(_at ?? now);
    _last = next;
    _at = now;
    if (before == null) return false;
    if (next == null ||
        next.bookId != before.bookId ||
        next.chapterIndex != before.chapterIndex) {
      return true;
    }
    final moved = next.position - before.position;
    final played = before.isPlaying ? passed * before.speed : Duration.zero;
    return moved < -_tolerance || moved > played + _tolerance;
  }
}
