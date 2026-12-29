import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

// Scroll views that go on under glass at the lower edge of the screen (the
// mini player, add-companion-texts task 2.35). How much is covered is the
// bottom padding of the [MediaQuery], as a `Scaffold` with `extendBody` tells
// it. Two things follow from it: the last item scrolls clear of the glass,
// and an item that is asked to show itself (keyboard focus, a screen reader,
// the cursor of a text field) is brought above the glass, not under it.

/// A [ListView] whose lower end may be covered. Without a [padding] it keeps
/// its end clear by itself, as every [ListView] does; with one, the caller
/// adds the covered part to it.
class CoveredListView extends ListView with _Covered {
  CoveredListView({super.key, super.controller, super.padding, super.children});

  CoveredListView.builder({
    super.key,
    super.controller,
    super.padding,
    required super.itemBuilder,
    super.itemCount,
  }) : super.builder();
}

/// A [CustomScrollView] whose lower end may be covered; it adds the room that
/// keeps its end clear after the last sliver.
class CoveredScrollView extends CustomScrollView with _Covered {
  const CoveredScrollView({
    super.key,
    super.controller,
    super.clipBehavior,
    super.slivers,
  });

  /// One [child], all of it built, for a page that is not a list. As with a
  /// `SingleChildScrollView` a screen reader knows all of it in full, not only
  /// what is near the window: a viewport cuts off what lies further away.
  CoveredScrollView.box({super.key, required Widget child})
    : super(
        slivers: [SliverToBoxAdapter(child: child)],
        scrollCacheExtent: const ScrollCacheExtent.pixels(_wholePage),
      );

  /// Longer than any page.
  static const double _wholePage = 100000;

  @override
  List<Widget> buildSlivers(BuildContext context) => [
    ...super.buildSlivers(context),
    SliverPadding(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
    ),
  ];
}

mixin _Covered on ScrollView {
  @override
  Widget buildViewport(
    BuildContext context,
    ViewportOffset offset,
    AxisDirection axisDirection,
    List<Widget> slivers,
  ) => _CoveredViewport(
    covered: MediaQuery.paddingOf(context).bottom,
    axisDirection: axisDirection,
    offset: offset,
    slivers: slivers,
    scrollCacheExtent: scrollCacheExtent,
    clipBehavior: clipBehavior,
  );
}

class _CoveredViewport extends Viewport {
  _CoveredViewport({
    required this.covered,
    required super.offset,
    super.axisDirection,
    super.slivers,
    super.scrollCacheExtent,
    super.clipBehavior,
  });

  final double covered;

  @override
  RenderViewport createRenderObject(BuildContext context) =>
      _RenderCoveredViewport(
        covered: covered,
        axisDirection: axisDirection,
        crossAxisDirection: Viewport.getDefaultCrossAxisDirection(
          context,
          axisDirection,
        ),
        offset: offset,
        scrollCacheExtent: scrollCacheExtent,
        clipBehavior: clipBehavior,
      );

  @override
  void updateRenderObject(BuildContext context, RenderViewport renderObject) {
    super.updateRenderObject(context, renderObject);
    (renderObject as _RenderCoveredViewport).covered = covered;
  }
}

class _RenderCoveredViewport extends RenderViewport {
  _RenderCoveredViewport({
    required this.covered,
    required super.crossAxisDirection,
    required super.offset,
    super.axisDirection,
    super.scrollCacheExtent,
    super.clipBehavior,
  });

  /// The height at the lower end that does not count as showing an item.
  double covered;

  /// [alignment] is a place in the part that is not covered.
  @override
  RevealedOffset getOffsetToReveal(
    RenderObject target,
    double alignment, {
    Rect? rect,
    Axis? axis,
  }) {
    final revealed = super.getOffsetToReveal(
      target,
      alignment,
      rect: rect,
      axis: axis,
    );
    final shift = covered * alignment;
    if (shift == 0 || axisDirection != AxisDirection.down) return revealed;
    return RevealedOffset(
      offset: revealed.offset + shift,
      rect: revealed.rect.translate(0, -shift),
    );
  }
}
