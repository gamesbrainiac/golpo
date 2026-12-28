import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader/reader_placement.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart';
import 'package:material_ui/material_ui.dart';

// The margin marker (add-companion-texts task 3.21, locate-by-listening task
// 6.7, spec "The marker grows with the reading"): a slim bar painted in the
// gutter of the estimated block, from the top of its text down to the
// estimated place. It is a shape and a position, never colour alone, and it is
// not a text style: the text is not touched, and the bar moves by repainting
// this one layer, never by rebuilding or repainting the text. It is decorative
// for screen readers: the paragraph it sits beside says "Audio is about here"
// instead ([ReaderMarkerLabel], task TXT-324), and no focus ever moves and
// nothing is announced when it moves.
//
// How it grows. The place comes once a second with the pace it goes on at
// ([ReaderMarker.perSecond]). In between, the bar takes a step whenever its
// end has moved by about one pixel of the screen, so a frame is drawn only
// when there is something to see (at most 25 a second, at the usual pace of a
// narrator about 20), and none while the audio stands still. When no new place
// comes the bar stops by itself.

/// Key of the painted marker.
const readerMarkerKey = ValueKey('reader-marker');

/// What a screen reader says of the paragraph the audio is estimated to be in
/// (spec "Margin marker and follow indicator").
const String readerMarkerLabel = 'Audio is about here';

/// How far below the top of a content of height [height] the marker ends for
/// the place [fraction] down it.
double readerMarkerEnd(double fraction, double height) =>
    readerMarkerMinLength +
    fraction.clamp(0.0, 1.0) * math.max(0, height - readerMarkerMinLength);

/// The least contrast the marker keeps against the margin (spec).
const double readerMarkerMinContrast = 3;

/// The colour of the marker on [styles]: the accent when it keeps
/// [readerMarkerMinContrast] against the page, otherwise the body text colour
/// (which always does).
Color readerMarkerColor(ReaderTextStyles styles, Color accent) {
  if (contrastRatio(accent, styles.background) >= readerMarkerMinContrast) {
    return accent;
  }
  return styles.body.color ?? accent;
}

/// Draws the marker over the row of block [block] of chapter [chapter], when
/// [marker] says it is there. Fills its parent (the row); ignores touches and
/// is outside the semantics tree.
class ReaderMarkerLayer extends StatelessWidget {
  const ReaderMarkerLayer({
    super.key,
    required this.marker,
    required this.chapter,
    required this.block,
    required this.enabled,
    required this.textTop,
    required this.color,
  });

  final ValueListenable<ReaderMarker?> marker;
  final int chapter;
  final int block;

  /// False while the block's chapter is not in memory (a placeholder row).
  final bool enabled;

  /// Where the block's content starts in the row, below the gap above it.
  final double textTop;
  final Color color;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ReaderMarker?>(
    valueListenable: marker,
    builder: (context, at, _) {
      if (!enabled ||
          at == null ||
          at.chapter != chapter ||
          at.block != block) {
        return const SizedBox.shrink();
      }
      return ExcludeSemantics(
        child: IgnorePointer(
          child: _GrowingMarker(at: at, textTop: textTop, color: color),
        ),
      );
    },
  );
}

/// Gives the paragraph the marker is beside the label [readerMarkerLabel]
/// for screen readers, and only that paragraph. The label is part of the
/// paragraph's semantics, never an announcement, so moving the estimate sends
/// nothing and moves no focus. [child] (the text) is built once and not
/// rebuilt when the marker moves.
class ReaderMarkerLabel extends StatelessWidget {
  const ReaderMarkerLabel({
    super.key,
    required this.marker,
    required this.chapter,
    required this.block,
    required this.enabled,
    required this.child,
  });

  final ValueListenable<ReaderMarker?> marker;
  final int chapter;
  final int block;
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ReaderMarker?>(
    valueListenable: marker,
    child: child,
    builder: (context, at, child) {
      final here =
          enabled && at != null && at.chapter == chapter && at.block == block;
      return Semantics(label: here ? readerMarkerLabel : null, child: child);
    },
  );
}

/// The longest the bar goes on without hearing of the audio. The next place
/// comes after a second.
const double _goesOnFor = 2;

/// A place this many seconds of reading away from the end of the bar is the
/// ordinary error of a position that is reported a few times a second.
const double _reportError = 1.5;

/// How long the bar takes to a corrected place, and to make up for an ordinary
/// error, in seconds.
const double _correctionTime = 0.45;
const double _catchUpTime = 1;

/// The least time between two steps of the growing bar.
const Duration _leastStep = Duration(milliseconds: 40);

enum _Move { none, wait, catchUp, correct }

/// The bar of one block. It lives as long as the audio is in the block, so the
/// next paragraph starts a new one.
class _GrowingMarker extends StatefulWidget {
  const _GrowingMarker({
    required this.at,
    required this.textTop,
    required this.color,
  });

  final ReaderMarker at;
  final double textTop;
  final Color color;

  @override
  State<_GrowingMarker> createState() => _GrowingMarkerState();
}

class _GrowingMarkerState extends State<_GrowingMarker> {
  late final ValueNotifier<double> _place = ValueNotifier(widget.at.fraction);
  bool _reducedMotion = false;

  /// The pace now, in fractions of the block a second.
  double _pace = 0;

  /// How the bar gets from [_from], where its end was, to the place.
  _Move _move = _Move.none;
  double _from = 0;

  /// The frame [ReaderMarker.fraction] is true for.
  Duration? _since;

  Timer? _timer;
  int? _frame;
  Duration _step = _leastStep;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (_since != null && reduced == _reducedMotion) return;
    _reducedMotion = reduced;
    _goOn(atOnce: true);
  }

  @override
  void didUpdateWidget(_GrowingMarker old) {
    super.didUpdateWidget(old);
    if (old.at != widget.at) _goOn(atOnce: widget.at.atOnce);
  }

  @override
  void dispose() {
    _stop();
    _place.dispose();
    super.dispose();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    final frame = _frame;
    if (frame != null) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(frame);
    }
    _frame = null;
  }

  /// A new place and pace. Called while a frame is built.
  void _goOn({required bool atOnce}) {
    _stop();
    final at = widget.at;
    final before = _pace;
    _pace = _reducedMotion ? 0 : at.perSecond;
    _from = _place.value;
    _since = SchedulerBinding.instance.currentFrameTimeStamp;
    final off = at.fraction - _from;
    final ordinary = math.max(before, _pace) * _reportError;
    _move = atOnce || _reducedMotion || off == 0
        ? _Move.none
        : off.abs() > ordinary
        ? _Move.correct
        // A little too far: it waits there for the narrator, it never seems
        // to read backwards.
        : off < 0
        ? _Move.wait
        : _Move.catchUp;
    _show(0);
  }

  /// Puts the end where it is [t] seconds after the place came, and plans the
  /// next step if there is one.
  void _show(double t) {
    final at = widget.at.fraction;
    final place = math.min(1, at + _pace * math.min(t, _goesOnFor)).toDouble();
    double toPlace(double part) => _from + (place - _from) * part;
    _place.value = switch (_move) {
      _Move.none => place,
      _Move.wait => math.max(_from, place),
      _Move.catchUp => toPlace(math.min(1, t / _catchUpTime)),
      _Move.correct => toPlace(
        Curves.easeOut.transform(math.min(1, t / _correctionTime)),
      ),
    };
    if (_move == _Move.correct && t < _correctionTime) {
      _nextFrame();
    } else if (_move == _Move.catchUp && t < _catchUpTime ||
        _pace > 0 && place < 1 && t < _goesOnFor) {
      _timer = Timer(_step, _nextFrame);
    }
  }

  void _nextFrame() =>
      _frame = SchedulerBinding.instance.scheduleFrameCallback((now) {
        _frame = null;
        _step = _timeOfOnePixel();
        _show((now - _since!).inMicroseconds / Duration.microsecondsPerSecond);
      });

  /// How long the end takes for one pixel of the screen. Not while a frame is
  /// built: the row may have no size yet.
  Duration _timeOfOnePixel() {
    final box = context.findRenderObject();
    final height = box is RenderBox && box.hasSize ? box.size.height : 0.0;
    final pixels = _pace * height * MediaQuery.devicePixelRatioOf(context);
    if (pixels <= 0) return _leastStep;
    final step = Duration(microseconds: (1000000 / pixels).round());
    return step < _leastStep ? _leastStep : step;
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      key: readerMarkerKey,
      size: Size.infinite,
      painter: ReaderMarkerPainter(
        place: _place,
        textTop: widget.textTop,
        color: widget.color,
        rtl: Directionality.of(context) == TextDirection.rtl,
      ),
    ),
  );
}

/// Paints the bar in the start gutter of a row of the given size (at the right
/// for a right-to-left text).
class ReaderMarkerPainter extends CustomPainter {
  const ReaderMarkerPainter({
    required this.place,
    required this.color,
    required this.rtl,
    this.textTop = 0,
  }) : super(repaint: place);

  /// How far down the content the bar ends now, in `[0, 1]`.
  final ValueListenable<double> place;

  /// Where the content starts in the row.
  final double textTop;
  final Color color;
  final bool rtl;

  /// The bounds of the whole bar in a row of [size].
  Rect markRect(Size size) {
    const gap = (readerGutterWidth - readerMarkerWidth) / 2;
    return Rect.fromLTWH(
      rtl ? size.width - gap - readerMarkerWidth : gap,
      textTop,
      readerMarkerWidth,
      readerMarkerEnd(place.value, size.height - textTop),
    );
  }

  /// The lower end of the bar in a row of [size], as long as the bar is at
  /// least: where the audio is.
  Rect endRect(Size size) {
    final bar = markRect(size);
    return Rect.fromLTRB(
      bar.left,
      bar.bottom - readerMarkerMinLength,
      bar.right,
      bar.bottom,
    );
  }

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    RRect.fromRectAndRadius(
      markRect(size),
      const Radius.circular(readerMarkerWidth / 2),
    ),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(ReaderMarkerPainter old) =>
      old.place != place ||
      old.textTop != textTop ||
      old.color != color ||
      old.rtl != rtl;
}
