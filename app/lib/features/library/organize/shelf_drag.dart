import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:golpo/features/library/organize/organize_text.dart';
import 'package:golpo/features/library/widgets/library_tile.dart'
    show libraryTileRadius;
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/adaptive_columns.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// Dragging a tile of the shelf (add-library spec, "Group by dragging").
//
// A tile is lifted by holding it, or at once by its handle in manual order.
// What letting go would do follows from where the finger is: the middle of
// another tile groups the two, the gap between two tiles (manual order only)
// moves the tile there. The shelf shows which of the two it is while the
// finger is there: an outline with words, or a line in the gap.
//
// The finger is compared with the tiles by hand instead of with `DragTarget`s:
// the gaps belong to no tile, and the shelf scrolls under a finger that does
// not move.

/// How much of each side of a tile belongs to the gap beside it, where tiles
/// stand side by side. With the gap of [shelfColumnGap] between them a finger
/// has 52 points to hit; on a phone with two columns that leaves the middle
/// 130 points or so of each tile to group.
const shelfGapReach = 16.0;

/// The same above and below a tile in a single column, where the gap of
/// [shelfLineGap] lies between them: 48 points.
const shelfLineGapReach = 12.0;

/// The size of the lifted cover, as a share of the tile's width (or of the
/// widest usual tile, when large text makes a tile wider).
const _liftedScale = 0.78;

/// Where the finger holds the lifted cover, as shares of its size: low and to
/// the right, so the words at the foot of the tile under the finger show.
const _liftedHold = Offset(0.7, 0.85);

/// Key of the lifted cover that follows the finger.
const shelfLiftedKey = ValueKey('shelf-lifted');

/// Key of the outline and words on the tile that would be grouped with.
const shelfGroupHintKey = ValueKey('shelf-group-hint');

/// Key of the words on a tile that takes no drop.
const shelfRefusedHintKey = ValueKey('shelf-refused-hint');

/// Key of the line in the gap a tile would move to.
const shelfGapHintKey = ValueKey('shelf-gap-hint');

/// Where on (or beside) a tile the finger is.
enum ShelfZone {
  /// In the gap before the tile.
  before,

  /// In the gap after it.
  after,

  /// On the middle: the two are grouped.
  group,

  /// On the middle of a folder the lifted item is in already.
  refused,
}

/// What letting go now would do: [zone] of the tile of [item].
@immutable
class ShelfHint {
  const ShelfHint(this.item, this.zone, {this.sideBySide = true});

  final LibraryItem item;
  final ShelfZone zone;

  /// Whether the tiles stand side by side (the line in the gap is upright) or
  /// in a single column.
  final bool sideBySide;

  /// The words on the tile; empty for a gap.
  String get text => switch (zone) {
    ShelfZone.before || ShelfZone.after => '',
    ShelfZone.group =>
      item is LibraryFolder ? addToFolderHint(item.title) : groupHintText,
    ShelfZone.refused => alreadyInFolderHint(item.title),
  };

  @override
  bool operator ==(Object other) =>
      other is ShelfHint &&
      other.item == item &&
      other.zone == zone &&
      other.sideBySide == sideBySide;

  @override
  int get hashCode => Object.hash(item, zone, sideBySide);
}

/// One drag at a time on one shelf: which tile is lifted, where the finger is
/// and what letting go would do.
class ShelfDragController extends ChangeNotifier {
  ShelfDragController({
    required this.visible,
    required this.onFinger,
    required this.onStop,
    required this.onDrop,
  });

  /// The part of the shelf on screen, in global coordinates; null while it is
  /// not laid out.
  final Rect? Function() visible;

  /// The finger moved with a lifted tile (to scroll near the edges).
  final void Function(Offset global) onFinger;

  /// The drag ended.
  final VoidCallback onStop;

  /// The item was let go where [ShelfHint] says.
  final void Function(LibraryItem item, ShelfHint hint) onDrop;

  /// The tiles as they stand on the shelf.
  List<LibraryItem> items = const [];

  /// Whether the gaps take a tile (manual order).
  bool reorderable = false;

  /// Whether the first tile stands there whatever the order is: it goes into
  /// no gap and nothing goes before it.
  bool firstFixed = false;

  /// Whether the last of [items] is the last tile the shelf builds.
  bool complete = true;

  final _tiles = <String, _ShelfTileState>{};
  LibraryItem? _lifted;
  Offset _travel = Offset.zero;
  bool _moved = false;
  Offset? _finger;
  ShelfHint? _hint;
  bool _disposed = false;

  /// The tile that is lifted, or null.
  LibraryItem? get lifted => _lifted;

  /// What letting go now would do, or null for nothing.
  ShelfHint? get hint => _hint;

  void _start(LibraryItem item) {
    if (_disposed || _lifted != null) return;
    _lifted = item;
    _travel = Offset.zero;
    _moved = false;
    notifyListeners();
  }

  void _update(LibraryItem item, DragUpdateDetails details) {
    if (_disposed || _lifted?.id != item.id) return;
    _travel += details.delta;
    if (!_moved && _travel.distance <= kTouchSlop) return;
    _moved = true;
    _finger = details.globalPosition;
    onFinger(details.globalPosition);
    refresh();
  }

  /// Looks again at what is under the finger: it moved, or the shelf did.
  void refresh() {
    final finger = _finger;
    final lifted = _lifted;
    if (_disposed || finger == null || lifted == null) return;
    final next = _hintAt(finger, lifted);
    if (next == _hint) return;
    _hint = next;
    notifyListeners();
  }

  /// Ends the drag of [item]. Answers whether the finger never moved, so it
  /// was a long press.
  bool _end(LibraryItem item) {
    if (_disposed || _lifted?.id != item.id) return false;
    final hint = _hint;
    final held = !_moved;
    _lifted = null;
    _finger = null;
    _hint = null;
    onStop();
    notifyListeners();
    if (hint != null && hint.zone != ShelfZone.refused) onDrop(item, hint);
    return held;
  }

  ShelfHint? _hintAt(Offset finger, LibraryItem lifted) {
    final view = visible();
    if (view == null || !view.contains(finger)) return null;
    final reorder =
        reorderable && !(firstFixed && items.firstOrNull?.id == lifted.id);
    Rect? last;
    for (final item in items) {
      final rect = _tiles[item.id]?.rect;
      if (rect == null) continue;
      if (item == items.last) last = rect;
      final sideBySide = rect.width * 2 <= view.width;
      // The half of every gap around the tile, and a hair more, so rounding
      // leaves no crack between two cells.
      final cell = Rect.fromLTRB(
        rect.left - shelfColumnGap / 2 - 0.5,
        rect.top - shelfLineGap / 2 - 0.5,
        rect.right + shelfColumnGap / 2 + 0.5,
        rect.bottom + shelfLineGap / 2 + 0.5,
      );
      if (!cell.contains(finger)) continue;
      // Back over its own place: letting go changes nothing.
      if (item.id == lifted.id) return null;
      final gap = _gapOf(finger, rect, sideBySide: sideBySide);
      if (reorder && gap != null) {
        return _gapHint(item, gap, lifted, sideBySide: sideBySide);
      }
      if (!rect.contains(finger)) return null;
      return ShelfHint(
        item,
        item is LibraryFolder && lifted.parentId == item.id
            ? ShelfZone.refused
            : ShelfZone.group,
      );
    }
    // Behind the last tile, in its line or below it.
    if (reorder && complete && last != null) {
      final below = finger.dy > last.bottom + shelfLineGap / 2;
      final beside =
          finger.dy > last.top - shelfLineGap / 2 &&
          finger.dx > last.right + shelfColumnGap / 2;
      if (below || beside) {
        return _gapHint(
          items.last,
          ShelfZone.after,
          lifted,
          sideBySide: last.width * 2 <= view.width,
        );
      }
    }
    return null;
  }

  /// The gap of the tile at [rect] the finger is in, or null on its middle.
  static ShelfZone? _gapOf(
    Offset finger,
    Rect rect, {
    required bool sideBySide,
  }) {
    if (!sideBySide) {
      if (finger.dy < rect.top + shelfLineGapReach) return ShelfZone.before;
      if (finger.dy > rect.bottom - shelfLineGapReach) return ShelfZone.after;
      return null;
    }
    if (finger.dx < rect.left + shelfGapReach) return ShelfZone.before;
    if (finger.dx > rect.right - shelfGapReach) return ShelfZone.after;
    if (finger.dy >= rect.top && finger.dy < rect.bottom) return null;
    // Between two lines: the nearer side.
    return finger.dx < rect.center.dx ? ShelfZone.before : ShelfZone.after;
  }

  /// The hint for the gap beside [item], or null where the lifted tile would
  /// stay where it is.
  ShelfHint? _gapHint(
    LibraryItem item,
    ShelfZone zone,
    LibraryItem lifted, {
    required bool sideBySide,
  }) {
    final movable = firstFixed ? items.sublist(1) : items;
    if (firstFixed && item.id == items.first.id) {
      if (zone == ShelfZone.before || movable.isEmpty) return null;
      // Behind the fixed tile is before the first that moves.
      return _gapHint(
        movable.first,
        ShelfZone.before,
        lifted,
        sideBySide: sideBySide,
      );
    }
    final from = movable.indexWhere((i) => i.id == lifted.id);
    final at = movable.indexWhere((i) => i.id == item.id);
    if (from < 0 || at < 0 || targetOf(item, zone, lifted) == from) return null;
    return ShelfHint(item, zone, sideBySide: sideBySide);
  }

  /// The place among the tiles that move where [lifted] ends up in the gap
  /// [zone] of [item].
  int targetOf(LibraryItem item, ShelfZone zone, LibraryItem lifted) {
    final movable = firstFixed ? items.sublist(1) : items;
    final from = movable.indexWhere((i) => i.id == lifted.id);
    final at = movable.indexWhere((i) => i.id == item.id);
    final gap = zone == ShelfZone.after ? at + 1 : at;
    return gap > from ? gap - 1 : gap;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Hands the tiles of a shelf its [ShelfDragController].
class ShelfDragScope extends InheritedWidget {
  const ShelfDragScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final ShelfDragController controller;

  @override
  bool updateShouldNotify(ShelfDragScope old) => controller != old.controller;
}

/// A tile of the shelf that can be lifted and that shows what dropping another
/// tile on it, or beside it, would do.
class ShelfTile extends StatefulWidget {
  const ShelfTile({
    super.key,
    required this.item,
    required this.liftable,
    required this.lifted,
    this.onHeld,
    this.highlighted = false,
    required this.child,
  });

  final LibraryItem item;

  /// Whether the tile can be dragged (not in filter results and not in
  /// selection mode).
  final bool liftable;

  /// Builds the cover that follows the finger, a square of the given side.
  final Widget Function(double size) lifted;

  /// Held and let go without moving; null where that does nothing.
  final VoidCallback? onHeld;

  /// Whether the tile stands on the highlight colour.
  final bool highlighted;

  /// The tile.
  final Widget child;

  @override
  State<ShelfTile> createState() => _ShelfTileState();
}

class _ShelfTileState extends State<ShelfTile>
    with AutomaticKeepAliveClientMixin {
  ShelfDragController? _controller;
  bool _isLifted = false;
  bool _otherLifted = false;
  ShelfHint? _hint;
  double _side = 0;

  /// The shelf scrolls while a tile is dragged; the tile must stay to hear
  /// where the finger goes.
  @override
  bool get wantKeepAlive => _isLifted;

  /// Where the tile is on screen, or null while it is not there.
  Rect? get rect {
    if (!mounted || !_onScreen) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// The line of a lifted tile that scrolled away is kept, but is nowhere.
  bool get _onScreen {
    final box = context.findRenderObject();
    return box is RenderBox &&
        box.attached &&
        box.getTransformTo(null).determinant() != 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = context
        .dependOnInheritedWidgetOfExactType<ShelfDragScope>()
        ?.controller;
    if (next == _controller) return;
    _leave();
    _controller = next?.._tiles[widget.item.id] = this;
    next?.addListener(_changed);
  }

  @override
  void didUpdateWidget(ShelfTile old) {
    super.didUpdateWidget(old);
    if (old.item.id == widget.item.id) return;
    final tiles = _controller?._tiles;
    if (tiles?[old.item.id] == this) tiles?.remove(old.item.id);
    tiles?[widget.item.id] = this;
  }

  void _leave() {
    _controller?.removeListener(_changed);
    final tiles = _controller?._tiles;
    if (tiles?[widget.item.id] == this) tiles?.remove(widget.item.id);
  }

  @override
  void dispose() {
    _leave();
    super.dispose();
  }

  void _changed() {
    final controller = _controller;
    if (controller == null) return;
    final lifted = controller.lifted;
    final isLifted = lifted?.id == widget.item.id;
    final otherLifted = lifted != null && !isLifted;
    final hint = controller.hint?.item.id == widget.item.id
        ? controller.hint
        : null;
    if (isLifted == _isLifted && otherLifted == _otherLifted && hint == _hint) {
      return;
    }
    setState(() {
      _isLifted = isLifted;
      _otherLifted = otherLifted;
      _hint = hint;
    });
    updateKeepAlive();
  }

  /// Wraps [child] so that dragging it drags the tile: after a hold, or
  /// at once ([atOnce], for the handle).
  Widget draggable({required bool atOnce, required Widget child}) {
    final item = widget.item;
    Offset anchor(Draggable<Object> _, BuildContext _, Offset _) {
      final box = context.findRenderObject()! as RenderBox;
      _side = math.min(box.size.width, shelfTileMaxWidth) * _liftedScale;
      // Large text makes the words two lines high: the cover goes up.
      final growth = MediaQuery.textScalerOf(context).scale(14) / 14 - 1;
      final dy = _liftedHold.dy + (growth * 0.3).clamp(0.0, 0.4);
      return Offset(_side * _liftedHold.dx, _side * dy);
    }

    final feedback = Builder(
      builder: (_) => _LiftedCover(child: widget.lifted(_side)),
    );
    // One tile at a time, also with two fingers.
    final drags = widget.liftable && !_otherLifted ? 1 : 0;
    void started() => _controller?._start(item);
    void moved(DragUpdateDetails d) => _controller?._update(item, d);
    void ended(DraggableDetails _) {
      final held = _controller?._end(item) ?? false;
      if (held && !atOnce) widget.onHeld?.call();
    }

    // Also when the tile went away in the middle of the drag.
    final controller = _controller;
    void cancelled(Velocity _, Offset _) => controller?._end(item);
    return atOnce
        ? Draggable<String>(
            data: item.id,
            maxSimultaneousDrags: drags,
            dragAnchorStrategy: anchor,
            onDragStarted: started,
            onDragUpdate: moved,
            onDragEnd: ended,
            onDraggableCanceled: cancelled,
            feedback: feedback,
            child: child,
          )
        : LongPressDraggable<String>(
            data: item.id,
            maxSimultaneousDrags: drags,
            dragAnchorStrategy: anchor,
            onDragStarted: started,
            onDragUpdate: moved,
            onDragEnd: ended,
            onDraggableCanceled: cancelled,
            feedback: feedback,
            child: child,
          );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final hint = _hint;
    return draggable(
      atOnce: false,
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.passthrough,
        children: [
          Opacity(opacity: _isLifted ? 0.3 : 1, child: widget.child),
          if (hint != null)
            switch (hint.zone) {
              ShelfZone.before || ShelfZone.after => _GapLine(hint: hint),
              ShelfZone.group || ShelfZone.refused => _GroupMark(
                hint: hint,
                highlighted: widget.highlighted,
              ),
            },
        ],
      ),
    );
  }
}

/// The handle a tile in manual order is dragged by at once, without holding
/// it first: a target of 48 by 44 points.
class ShelfTileHandle extends StatelessWidget {
  const ShelfTileHandle({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tile = context.findAncestorStateOfType<_ShelfTileState>();
    return tile?.draggable(atOnce: true, child: child) ?? child;
  }
}

/// The cover that follows the finger: a little turned, with a shadow.
class _LiftedCover extends StatelessWidget {
  const _LiftedCover({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      key: shelfLiftedKey,
      angle: -5 * math.pi / 180,
      child: Material(
        type: MaterialType.transparency,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(libraryTileRadius),
            boxShadow: const [
              BoxShadow(
                color: Color(0x99000000),
                blurRadius: 24,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

/// The outline around the cover of the tile under the finger and the words
/// at its foot. A folder that has the item already has the words only.
class _GroupMark extends StatelessWidget {
  const _GroupMark({required this.hint, required this.highlighted});

  final ShelfHint hint;
  final bool highlighted;

  /// How far the outline stands off the cover.
  static const _off = 6.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final refused = hint.zone == ShelfZone.refused;
    return Positioned(
      left: -_off,
      top: -_off,
      right: -_off,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: AspectRatio(
            aspectRatio: 1,
            child: Container(
              key: refused ? shelfRefusedHintKey : shelfGroupHintKey,
              alignment: Alignment.bottomCenter,
              padding: const EdgeInsets.all(_off + GolpoSpacing.sm - 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(libraryTileRadius + _off),
                border: Border.all(
                  color: refused
                      ? Colors.transparent
                      : highlighted
                      ? palette.onPlaying
                      : palette.accent,
                  width: 3,
                ),
              ),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: GolpoSpacing.sm,
                  vertical: GolpoSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: refused ? palette.raised : palette.accent,
                  borderRadius: BorderRadius.circular(GolpoRadii.sm),
                ),
                child: Text(
                  hint.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: refused ? palette.text : palette.onAccent,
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

/// The line in the gap the lifted tile would move to. It has a rim of the
/// ground colour, so it also shows beside the highlighted tile, which has the
/// same colour, and stays within [shelfTileBleed], beyond which the shelf
/// is cut.
class _GapLine extends StatelessWidget {
  const _GapLine({required this.hint});

  final ShelfHint hint;

  static const _thickness = 8.0;

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    final before = hint.zone == ShelfZone.before;
    final line = IgnorePointer(
      child: DecoratedBox(
        key: shelfGapHintKey,
        decoration: BoxDecoration(
          color: palette.accent,
          border: Border.all(color: palette.ground, width: 2),
          borderRadius: BorderRadius.circular(_thickness / 2),
        ),
      ),
    );
    if (hint.sideBySide) {
      return Positioned(
        top: 0,
        bottom: 0,
        left: before ? -shelfTileBleed : null,
        right: before ? null : -shelfTileBleed,
        width: _thickness,
        child: line,
      );
    }
    const off = -(shelfLineGap + _thickness) / 2;
    return Positioned(
      left: 0,
      right: 0,
      top: before ? off : null,
      bottom: before ? null : off,
      height: _thickness,
      child: line,
    );
  }
}
