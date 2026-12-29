import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const playerScrubberKey = ValueKey('player-scrubber');
const playerElapsedKey = ValueKey('player-elapsed');
const playerChapterRemainingKey = ValueKey('player-chapter-remaining');
const playerBookRemainingKey = ValueKey('player-book-remaining');

/// Height of the touch target of the scrubber (at least 44 pt).
const double scrubberTouchHeight = 48;

/// The same in the compact form.
const double _compactTouchHeight = GolpoSizes.minTapTarget;

/// The shortest bar that stands between its two times in the compact form;
/// with less room the times go below it.
const double _minBarBeside = 120;

/// The same on the slim row over the text, which has no height for the times
/// below the bar.
const double _slimMinBarBeside = 72;

/// While audio plays the spoken position only changes every this many
/// seconds, so a screen reader that has the scrubber focused is not read a new
/// value every second. Paused, dragging and after an adjustment it is exact.
const int spokenValueBucketSeconds = 10;

const double _thumbRadius = 8;
const double _trackHeight = 4;

/// Clock style `m:ss`, or `h:mm:ss` from one hour on. Whole seconds; the
/// fraction is dropped (rounded down), so an elapsed time never runs ahead.
String formatClock(Duration d) {
  final total = d.isNegative ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final ss = s.toString().padLeft(2, '0');
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$ss';
  return '$m:$ss';
}

/// [formatClock] of a time that counts down: a fraction of a second left
/// still shows as one second, so 0:00 means the end has been reached.
String formatRemaining(Duration d) => formatClock(_ceilToSecond(d));

Duration _ceilToMinute(Duration d) {
  if (d.isNegative) return Duration.zero;
  final micros = d.inMicroseconds;
  const minute = 60 * 1000000;
  return Duration(minutes: (micros + minute - 1) ~/ minute);
}

Duration _ceilToSecond(Duration d) {
  if (d.isNegative) return Duration.zero;
  final micros = d.inMicroseconds;
  return Duration(seconds: (micros + 999999) ~/ 1000000);
}

/// A time as spoken words: `12 minutes 3 seconds`; zero parts are left out.
String spokenDuration(Duration d) {
  final total = d.isNegative ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String unit(int n, String word) => '$n $word${n == 1 ? '' : 's'}';
  final parts = [
    if (h > 0) unit(h, 'hour'),
    if (m > 0) unit(m, 'minute'),
    if (s > 0) unit(s, 'second'),
  ];
  return parts.isEmpty ? unit(0, 'second') : parts.join(' ');
}

/// The scrubber's spoken value: `12 minutes 3 seconds of 40 minutes`.
String spokenPosition(Duration elapsed, Duration length) =>
    '${spokenDuration(elapsed)} of ${spokenDuration(length)}';

/// [d] rounded down to a multiple of [seconds] whole seconds.
Duration _floorTo(Duration d, int seconds) {
  final total = d.isNegative ? 0 : d.inSeconds;
  return Duration(seconds: total - total % seconds);
}

/// Wall-clock time for [audio] at [speed]: audio divided by speed.
Duration atSpeed(Duration audio, double speed) {
  final safe = speed.isFinite && speed > 0 ? speed : 1.0;
  return Duration(microseconds: (audio.inMicroseconds / safe).round());
}

/// The style of the clocks beside the scrubber.
TextStyle? _clockStyle(BuildContext context, {required bool compact}) {
  final theme = Theme.of(context);
  final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
  return (compact ? theme.textTheme.bodySmall : theme.textTheme.bodyMedium)
      ?.copyWith(
        // On the glass over the text the times have the full colour.
        color: compact ? palette.text : palette.textSecondary,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
}

/// The width [clock] takes at most: figures are all as wide as a zero, so
/// the layout does not change from one second to the next.
double _clockWidth(BuildContext context, String clock, TextStyle? style) =>
    TextPainter.computeWidth(
      text: TextSpan(text: clock.replaceAll(RegExp(r'\d'), '0'), style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );

/// The width in which the compact scrubber of [state] keeps a comfortable bar
/// between its two times, wherever in the chapter the audio is.
double compactScrubberWidth(BuildContext context, PlaybackState state) {
  final style = _clockStyle(context, compact: true);
  final length = state.chapterDuration;
  return _clockWidth(context, formatClock(length), style) +
      _clockWidth(
        context,
        '-${formatRemaining(atSpeed(length, state.speed))}',
        style,
      ) +
      2 * GolpoSpacing.md +
      _minBarBeside;
}

/// The scrubber of the full-screen player: the bar spans the current chapter;
/// below it are the chapter's elapsed time (left), the chapter's remaining
/// time at the current speed (right) and the book's remaining time at the
/// current speed (centred).
///
/// Dragging previews the target in the times and the bar and does not touch
/// the engine; the one seek happens when the finger lifts. A cancelled drag
/// (the system takes the touch away) puts everything back and does not seek.
/// Engine position updates are ignored for display while a drag is on, and
/// the drag keeps the chapter it started in.
///
/// The [compact] form is one line, the times at the ends of the bar; the
/// book's remaining time is then part of the bar's spoken label.
class PlayerScrubber extends StatefulWidget {
  const PlayerScrubber({
    required this.state,
    required this.engine,
    this.compact = false,
    this.slim = false,
    super.key,
  });

  final PlaybackState state;
  final PlaybackEngine engine;

  /// The form for the panel over the text (add-companion-texts task 2.33).
  final bool compact;

  /// With [compact]: a shorter bar still keeps its times beside it.
  final bool slim;

  @override
  State<PlayerScrubber> createState() => _PlayerScrubberState();
}

class _PlayerScrubberState extends State<PlayerScrubber> {
  // Chapter the drag started in, and the previewed position inside it.
  Duration _dragChapterStart = Duration.zero;
  Duration _dragChapterLength = Duration.zero;
  Duration _dragTarget = Duration.zero;
  bool _dragging = false;

  // Flutter reports a cancelled pointer after an accepted drag as a drag end;
  // the raw pointer event tells the two apart (it arrives first).
  bool _pointerCancelled = false;

  // A released seek that the engine has not finished: keeps showing the
  // target so the thumb does not flick back to the old position.
  Duration? _settling;
  int _seekSerial = 0;

  final _focus = FocusNode(debugLabel: 'player scrubber');
  bool _focused = false;

  // The bar keeps its element (and a drag that is on) when the times move
  // from below it to beside it.
  final _barKey = GlobalKey(debugLabel: 'player scrubber bar');

  PlaybackState get _state => widget.state;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// Moves the position by the skip interval (forward or back), inside the
  /// current chapter, with one seek. Does nothing at the ends, where the
  /// position cannot move further. Works from the position on show, so
  /// adjustments that follow one another add up before the engine catches up.
  void _nudge({required bool forward}) {
    if (!_enabled || _dragging) return;
    final length = _settling != null
        ? _dragChapterLength
        : _state.chapterDuration;
    final chapterStart = _settling != null
        ? _dragChapterStart
        : _state.chapterStart;
    final from = _settling ?? _state.positionInChapter;
    final target = _stepped(from, length, forward: forward);
    if (target == from) return;
    unawaited(_seek(chapterStart, target));
  }

  Duration _stepped(Duration from, Duration length, {required bool forward}) {
    final step = forward
        ? widget.engine.skipForwardInterval
        : widget.engine.skipBackInterval;
    final raw = forward ? from + step : from - step;
    if (raw < Duration.zero) return Duration.zero;
    return raw > length ? length : raw;
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowUp) {
      _nudge(forward: true);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowDown) {
      _nudge(forward: false);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool get _enabled =>
      _state.timeline != null &&
      _state.chapterDuration > Duration.zero &&
      _state.error == null;

  Duration _fromDx(double dx, double width, Duration length) {
    final track = width - 2 * _thumbRadius;
    if (track <= 0) return Duration.zero;
    final fraction = ((dx - _thumbRadius) / track).clamp(0.0, 1.0);
    return Duration(microseconds: (length.inMicroseconds * fraction).round());
  }

  void _start(DragStartDetails d, double width) {
    if (!_enabled) return;
    _pointerCancelled = false;
    setState(() {
      _dragging = true;
      _dragChapterStart = _state.chapterStart;
      _dragChapterLength = _state.chapterDuration;
      _dragTarget = _fromDx(d.localPosition.dx, width, _dragChapterLength);
    });
  }

  void _update(DragUpdateDetails d, double width) {
    if (!_dragging) return;
    setState(() {
      _dragTarget = _fromDx(d.localPosition.dx, width, _dragChapterLength);
    });
  }

  void _end() {
    if (!_dragging) return;
    setState(() => _dragging = false);
    if (_pointerCancelled) return;
    unawaited(_seek(_dragChapterStart, _dragTarget));
  }

  void _cancel() {
    if (!_dragging) return;
    setState(() => _dragging = false);
  }

  void _tap(TapUpDetails d, double width) {
    if (!_enabled || _dragging) return;
    final length = _state.chapterDuration;
    final target = _fromDx(d.localPosition.dx, width, length);
    unawaited(_seek(_state.chapterStart, target));
  }

  Future<void> _seek(Duration chapterStart, Duration target) async {
    final serial = ++_seekSerial;
    setState(() {
      _dragChapterStart = chapterStart;
      _dragChapterLength = _state.chapterDuration;
      _settling = target;
    });
    await widget.engine.seek(chapterStart + target);
    if (!mounted || serial != _seekSerial) return;
    setState(() => _settling = null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final state = _state;

    // What is shown: the drag preview, the seek being settled, or the engine.
    final held = _dragging || _settling != null;
    final length = held ? _dragChapterLength : state.chapterDuration;
    final chapterStart = held ? _dragChapterStart : state.chapterStart;
    final elapsed = _dragging
        ? _dragTarget
        : (_settling ?? state.positionInChapter);
    final chapterLeft = atSpeed(length - elapsed, state.speed);
    final bookLeft = atSpeed(state.total - chapterStart - elapsed, state.speed);
    final fraction = length > Duration.zero
        ? (elapsed.inMicroseconds / length.inMicroseconds).clamp(0.0, 1.0)
        : 0.0;

    final compact = widget.compact;
    final timeStyle = _clockStyle(context, compact: compact);
    // Spoken to the whole minute, so it does not change every second.
    final spokenBookLeft =
        '${spokenDuration(_ceilToMinute(bookLeft))} left in book';

    final bar = KeyedSubtree(
      key: _barKey,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          // Keyboard and switch access: arrow keys step by the skip
          // interval; the ring shows where the focus is (keyboard only).
          final ring =
              _focused &&
              FocusManager.instance.highlightMode ==
                  FocusHighlightMode.traditional;
          // Held (dragging or settling) and paused values are exact; while
          // playing they move in coarse steps (see
          // [spokenValueBucketSeconds]).
          final coarse = state.isPlaying && !held;
          final spoken = coarse
              ? _floorTo(elapsed, spokenValueBucketSeconds)
              : elapsed;
          return Focus(
            focusNode: _focus,
            canRequestFocus: _enabled,
            onKeyEvent: _key,
            onFocusChange: (focused) => setState(() => _focused = focused),
            child: Semantics(
              slider: true,
              enabled: _enabled,
              label: compact ? 'Position, $spokenBookLeft' : 'Position',
              value: spokenPosition(spoken, length),
              increasedValue: spokenPosition(
                _stepped(elapsed, length, forward: true),
                length,
              ),
              decreasedValue: spokenPosition(
                _stepped(elapsed, length, forward: false),
                length,
              ),
              onIncrease: _enabled ? () => _nudge(forward: true) : null,
              onDecrease: _enabled ? () => _nudge(forward: false) : null,
              excludeSemantics: true,
              child: Listener(
                onPointerCancel: (_) => _pointerCancelled = true,
                child: GestureDetector(
                  key: playerScrubberKey,
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (d) => _start(d, width),
                  onHorizontalDragUpdate: (d) => _update(d, width),
                  onHorizontalDragEnd: (_) => _end(),
                  onHorizontalDragCancel: _cancel,
                  onTapUp: (d) => _tap(d, width),
                  child: SizedBox(
                    height: compact ? _compactTouchHeight : scrubberTouchHeight,
                    width: width,
                    child: CustomPaint(
                      painter: ScrubberBarPainter(
                        fraction: fraction,
                        active: palette.accent,
                        // On the panel over the text anything may shine
                        // through: the plain muted tone keeps 3:1 there.
                        track: compact
                            ? palette.muted
                            : progressTrackColor(palette, palette.ground),
                        enlarged: _dragging,
                        ring: ring,
                        ringColor: palette.text,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    // The scrubber's spoken value already says where the listener is in the
    // chapter, so the two clocks are not read again.
    final elapsedText = formatClock(elapsed);
    final leftText = '-${formatRemaining(chapterLeft)}';
    final elapsedClock = ExcludeSemantics(
      child: Text(elapsedText, key: playerElapsedKey, style: timeStyle),
    );
    final leftClock = ExcludeSemantics(
      child: Text(leftText, key: playerChapterRemainingKey, style: timeStyle),
    );
    // The two times sit at the ends of the bar; when large text leaves no
    // room for both on one line, the second wraps below the first.
    final clocksBelow = SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: GolpoSpacing.xxl,
        children: [elapsedClock, leftClock],
      ),
    );
    if (compact) {
      return LayoutBuilder(
        builder: (context, box) {
          final clocks =
              _clockWidth(context, elapsedText, timeStyle) +
              _clockWidth(context, leftText, timeStyle);
          final beside = box.maxWidth - clocks - 2 * GolpoSpacing.md;
          final least = widget.slim ? _slimMinBarBeside : _minBarBeside;
          if (beside < math.min(least, box.maxWidth)) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [bar, clocksBelow],
            );
          }
          return Row(
            children: [
              elapsedClock,
              const SizedBox(width: GolpoSpacing.md),
              Expanded(child: bar),
              const SizedBox(width: GolpoSpacing.md),
              leftClock,
            ],
          );
        },
      );
    }
    return Column(
      children: [
        bar,
        clocksBelow,
        const SizedBox(height: GolpoSpacing.xs),
        Semantics(
          label: spokenBookLeft,
          excludeSemantics: true,
          child: Text(
            '${formatRemaining(bookLeft)} left in book',
            key: playerBookRemainingKey,
            textAlign: TextAlign.center,
            style: timeStyle,
          ),
        ),
      ],
    );
  }
}

/// The unfilled part of a progress bar drawn on [base]: the muted tone mixed
/// towards [base], which keeps 3:1 against it in both themes (the palette's
/// outline tone is a hairline colour, about 1.2:1 on the ground).
Color progressTrackColor(GolpoPalette palette, Color base) =>
    Color.lerp(base, palette.muted, 0.75)!;

class ScrubberBarPainter extends CustomPainter {
  ScrubberBarPainter({
    required this.fraction,
    required this.active,
    required this.track,
    required this.enlarged,
    required this.ring,
    required this.ringColor,
  });

  final double fraction;
  final Color active;
  final Color track;
  final bool enlarged;

  /// A focus ring around the thumb, in [ringColor].
  final bool ring;
  final Color ringColor;

  @override
  void paint(Canvas canvas, Size size) {
    const left = _thumbRadius;
    final right = size.width - _thumbRadius;
    final y = size.height / 2;
    final x = left + (right - left) * fraction;
    final stroke = Paint()
      ..strokeWidth = _trackHeight
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(Offset(left, y), Offset(right, y), stroke..color = track)
      ..drawLine(Offset(left, y), Offset(x, y), stroke..color = active)
      ..drawCircle(
        Offset(x, y),
        enlarged ? _thumbRadius * 1.4 : _thumbRadius,
        Paint()..color = active,
      );
    if (ring) {
      canvas.drawCircle(
        Offset(x, y),
        _thumbRadius + 6,
        Paint()
          ..color = ringColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(ScrubberBarPainter old) =>
      old.fraction != fraction ||
      old.active != active ||
      old.track != track ||
      old.enlarged != enlarged ||
      old.ring != ring ||
      old.ringColor != ringColor;
}
