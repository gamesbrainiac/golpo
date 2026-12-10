import 'dart:async';

import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const playerScrubberKey = ValueKey('player-scrubber');
const playerElapsedKey = ValueKey('player-elapsed');
const playerChapterRemainingKey = ValueKey('player-chapter-remaining');
const playerBookRemainingKey = ValueKey('player-book-remaining');

/// Height of the touch target of the scrubber (at least 44 pt).
const double scrubberTouchHeight = 48;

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

/// Wall-clock time for [audio] at [speed]: audio divided by speed.
Duration atSpeed(Duration audio, double speed) {
  final safe = speed.isFinite && speed > 0 ? speed : 1.0;
  return Duration(microseconds: (audio.inMicroseconds / safe).round());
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
class PlayerScrubber extends StatefulWidget {
  const PlayerScrubber({required this.state, required this.engine, super.key});

  final PlaybackState state;
  final PlaybackEngine engine;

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

  PlaybackState get _state => widget.state;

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

    final timeStyle = theme.textTheme.bodyMedium?.copyWith(
      color: palette.textSecondary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Column(
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth;
            return Semantics(
              label: 'Position',
              value: '${spokenDuration(elapsed)} of ${spokenDuration(length)}',
              slider: true,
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
                    height: scrubberTouchHeight,
                    width: width,
                    child: CustomPaint(
                      painter: _BarPainter(
                        fraction: fraction,
                        active: palette.accent,
                        track: palette.outline,
                        enlarged: _dragging,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        // The two times sit at the ends of the bar; when large text leaves no
        // room for both on one line, the second wraps below the first.
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: GolpoSpacing.xxl,
            children: [
              Text(
                formatClock(elapsed),
                key: playerElapsedKey,
                style: timeStyle,
              ),
              Text(
                '-${formatRemaining(chapterLeft)}',
                key: playerChapterRemainingKey,
                style: timeStyle,
              ),
            ],
          ),
        ),
        const SizedBox(height: GolpoSpacing.xs),
        Text(
          '${formatRemaining(bookLeft)} left in book',
          key: playerBookRemainingKey,
          textAlign: TextAlign.center,
          style: timeStyle,
        ),
      ],
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter({
    required this.fraction,
    required this.active,
    required this.track,
    required this.enlarged,
  });

  final double fraction;
  final Color active;
  final Color track;
  final bool enlarged;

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
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.fraction != fraction ||
      old.active != active ||
      old.track != track ||
      old.enlarged != enlarged;
}
