import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:golpo/widgets/adaptive_columns.dart' show shelfTileBleed;
import 'package:material_ui/material_ui.dart';

/// Lays [child] out in the room it is given, and when that room is shorter
/// than [minHeight] gives the child [minHeight] instead and lets the user
/// scroll the child inside the room (a drag, the mouse wheel, the
/// accessibility scroll actions, the keyboard's focus, and a child asking to
/// be shown). A list in the child that is dragged past its end moves it on, so
/// that what is last in the list comes out from under the mini player.
///
/// The child keeps a bounded height either way, so a list inside it (an
/// `Expanded` in a `Column`) stays lazy and scrolls by itself. In a window
/// tall enough the child gets exactly the constraints it would get without
/// this widget, and no scrollable is added to the tree.
///
/// This is not a `LayoutBuilder` plus a `SingleChildScrollView`: the choice
/// is made while the box is laid out, so the child is built with the rest of
/// the frame (a builder would build it during layout, a frame later in what
/// the first-frame tests see) and the tree has the same shape in every
/// window.
class ShortWindowScroll extends StatelessWidget {
  const ShortWindowScroll({
    super.key,
    required this.minHeight,
    this.covered = 0,
    required this.child,
  });

  /// The height the child gets at least.
  final double minHeight;

  /// The height at the lower end that lies under the mini player: a child that
  /// asks to be shown is brought above it.
  final double covered;

  final Widget child;

  @override
  Widget build(BuildContext context) => _ShortWindowScroll(
    minHeight: minHeight,
    covered: covered,
    child: NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        final box = context.findRenderObject();
        if (box is RenderShortWindowScroll &&
            notification.depth == 0 &&
            notification.metrics.axis == Axis.vertical) {
          box._scrollBy(_pastTheEnd(notification));
        }
        return false;
      },
      child: child,
    ),
  );

  /// How far [notification] is a list dragged past one of its ends. Android's
  /// list stands still then and says by how much; the one of iOS gives way.
  static double _pastTheEnd(ScrollNotification notification) {
    if (notification is OverscrollNotification) return notification.overscroll;
    if (notification is! ScrollUpdateNotification) return 0;
    final dragged = -(notification.dragDetails?.primaryDelta ?? 0);
    final metrics = notification.metrics;
    final isPast = dragged > 0
        ? metrics.pixels > metrics.maxScrollExtent
        : metrics.pixels < metrics.minScrollExtent;
    return isPast ? dragged : 0;
  }
}

class _ShortWindowScroll extends SingleChildRenderObjectWidget {
  const _ShortWindowScroll({
    required this.minHeight,
    required this.covered,
    required Widget super.child,
  });

  final double minHeight;
  final double covered;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderShortWindowScroll(minHeight, covered: covered);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderShortWindowScroll renderObject,
  ) => renderObject
    ..minHeight = minHeight
    ..covered = covered;
}

/// The render object of [ShortWindowScroll].
class RenderShortWindowScroll extends RenderBox
    with RenderObjectWithChildMixin<RenderBox> {
  RenderShortWindowScroll(this._minHeight, {this.covered = 0});

  double covered;

  double _minHeight;
  double _offset = 0;
  double _maxOffset = 0;
  final LayerHandle<ClipRectLayer> _clipLayer = LayerHandle<ClipRectLayer>();
  late final VerticalDragGestureRecognizer _drag =
      VerticalDragGestureRecognizer(debugOwner: this)
        ..onUpdate = (details) => _scrollBy(-details.delta.dy);

  set minHeight(double value) {
    if (value == _minHeight) return;
    _minHeight = value;
    markNeedsLayout();
  }

  bool get _scrolls => _maxOffset > 0;

  void _scrollBy(double delta) => _setOffset(_offset + delta);

  void _setOffset(double value) {
    final next = value.clamp(0.0, _maxOffset);
    if (next == _offset) return;
    _offset = next;
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! ParentData) child.parentData = ParentData();
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    final room = constraints.maxHeight;
    if (!constraints.hasBoundedHeight || room >= _minHeight) {
      child.layout(constraints, parentUsesSize: true);
      size = constraints.constrain(child.size);
      _maxOffset = 0;
    } else {
      child.layout(
        constraints.copyWith(minHeight: _minHeight, maxHeight: _minHeight),
        parentUsesSize: true,
      );
      size = constraints.constrain(Size(child.size.width, room));
      _maxOffset = child.size.height - size.height;
    }
    _offset = _offset.clamp(0.0, _maxOffset);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    final room = constraints.maxHeight;
    if (!constraints.hasBoundedHeight || room >= _minHeight) {
      return constraints.constrain(child.getDryLayout(constraints));
    }
    final inner = child.getDryLayout(
      constraints.copyWith(minHeight: _minHeight, maxHeight: _minHeight),
    );
    return constraints.constrain(Size(inner.width, room));
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      child?.getMinIntrinsicWidth(height) ?? 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      child?.getMaxIntrinsicWidth(height) ?? 0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      child?.getMinIntrinsicHeight(width) ?? 0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      child?.getMaxIntrinsicHeight(width) ?? 0;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      _scrolls ? null : child?.getDistanceToActualBaseline(baseline);

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (!_scrolls) {
      _clipLayer.layer = null;
      context.paintChild(child, offset);
      return;
    }
    _clipLayer.layer = context.pushClipRect(
      needsCompositing,
      offset,
      _clip,
      (context, offset) =>
          context.paintChild(child, offset - Offset(0, _offset)),
      oldLayer: _clipLayer.layer,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (_scrolls) transform.translateByDouble(0, -_offset, 0, 1);
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject child) =>
      _scrolls ? _clip : null;

  /// What shows while it scrolls: cut above and below only. A shelf tile's
  /// background reaches into the screen's padding at the sides.
  Rect get _clip => Rect.fromLTRB(
    -shelfTileBleed,
    0,
    size.width + shelfTileBleed,
    size.height,
  );

  @override
  bool hitTestSelf(Offset position) => _scrolls;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    return result.addWithPaintOffset(
      offset: Offset(0, -_offset),
      position: position,
      hitTest: (result, transformed) =>
          child.hitTest(result, position: transformed),
    );
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (!_scrolls) return;
    if (event is PointerDownEvent) {
      _drag.addPointer(event);
    } else if (event is PointerScrollEvent) {
      GestureBinding.instance.pointerSignalResolver.register(
        event,
        (event) => _scrollBy((event as PointerScrollEvent).scrollDelta.dy),
      );
    }
  }

  void _reveal(RenderObject descendant, [Rect? rect]) {
    if (!_scrolls) return;
    final bounds = MatrixUtils.transformRect(
      descendant.getTransformTo(this),
      rect ?? descendant.paintBounds,
    );
    if (bounds.top < 0) {
      _scrollBy(bounds.top);
    } else if (bounds.bottom > size.height - covered) {
      _scrollBy(bounds.bottom - (size.height - covered));
    }
  }

  // The keyboard's focus moves only a `Scrollable` by itself, and this is
  // none: it follows the focus here, after the frame in which a list in it
  // has moved.
  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    FocusManager.instance.addListener(_focusMoved);
  }

  @override
  void detach() {
    FocusManager.instance.removeListener(_focusMoved);
    super.detach();
  }

  void _focusMoved() {
    if (!_scrolls) return;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        final context = FocusManager.instance.primaryFocus?.context;
        if (!attached || context == null || !context.mounted) return;
        final focused = context.findRenderObject();
        if (focused == null || !focused.attached) return;
        for (var o = focused.parent; o != null; o = o.parent) {
          if (o == this) return _reveal(focused);
        }
      })
      ..ensureVisualUpdate();
  }

  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    if (descendant != null) _reveal(descendant, rect);
    super.showOnScreen(
      descendant: descendant ?? this,
      rect: rect,
      duration: duration,
      curve: curve,
    );
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (!_scrolls) return;
    config
      ..scrollPosition = _offset
      ..scrollExtentMin = 0
      ..scrollExtentMax = _maxOffset;
    if (_offset > 0) {
      config.onScrollDown = () => _scrollBy(-size.height * 0.8);
    }
    if (_offset < _maxOffset) {
      config.onScrollUp = () => _scrollBy(size.height * 0.8);
    }
  }

  @override
  void dispose() {
    _drag.dispose();
    _clipLayer.layer = null;
    super.dispose();
  }
}
