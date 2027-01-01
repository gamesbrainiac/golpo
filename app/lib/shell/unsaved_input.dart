/// Asks before typed input that is not saved is dropped (settings-overview
/// design D7).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:golpo/features/library/widgets/scrolling_dialog.dart';
import 'package:material_ui/material_ui.dart';

const unsavedInputTitle = 'Leave without saving?';
const unsavedInputBody = 'What you typed here is not saved and would be lost.';
const unsavedInputKeep = 'Keep editing';
const unsavedInputLeave = 'Leave without saving';

const unsavedInputKeepKey = ValueKey('unsaved-input-keep');
const unsavedInputLeaveKey = ValueKey('unsaved-input-leave');

/// Smallest target on Android (the stricter of 44 pt and 48 dp).
const _minTarget = Size(48, 48);

/// Holds the page it is in while something typed in [child] is not saved.
///
/// Every way out that would drop the input asks first: Back and its gestures,
/// and, on a page of a `SubPageRoute`, everything that goes through the router
/// (another row or tab, a link, a notification). What was typed is neither
/// shown in the question nor known here.
class UnsavedInput extends StatefulWidget {
  const UnsavedInput({
    required this.fields,
    required this.isUnsaved,
    required this.onDrop,
    required this.child,
    super.key,
  });

  /// Tells of every change that is typed.
  final Listenable fields;

  /// Whether something would be lost now.
  final ValueGetter<bool> isUnsaved;

  /// Puts back what is saved: the page can stay open behind another tab.
  /// Nothing is unsaved afterwards.
  final VoidCallback onDrop;

  final Widget child;

  /// Whether the page of [context] may drop what is typed there. Asks when
  /// there is something; a page calls it before a way on of its own that the
  /// router does not see as leaving.
  static Future<bool> mayDrop(BuildContext context) async =>
      await context.findAncestorStateOfType<_UnsavedInputState>()?._mayDrop() ??
      true;

  @override
  State<UnsavedInput> createState() => _UnsavedInputState();
}

class _UnsavedInputState extends State<UnsavedInput>
    implements PopEntry<Object?> {
  @override
  late final ValueNotifier<bool> canPopNotifier = ValueNotifier(
    !widget.isUnsaved(),
  );

  ModalRoute<Object?>? _route;
  PageHold? _hold;

  /// The open question. Everybody who asks meanwhile gets its answer.
  Future<bool>? _question;
  var _asks = 0;

  @override
  void initState() {
    super.initState();
    widget.fields.addListener(_update);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _route) {
      _route?.unregisterPopEntry(this);
      _route = route?..registerPopEntry(this);
    }
    final hold = PageHold.maybeOf(context);
    if (hold != _hold) {
      _hold?._inputs.remove(this);
      _hold = hold?.._inputs.add(this);
    }
  }

  @override
  void didUpdateWidget(UnsavedInput old) {
    super.didUpdateWidget(old);
    if (old.fields != widget.fields) {
      old.fields.removeListener(_update);
      widget.fields.addListener(_update);
    }
    // What is saved may be new.
    _update();
  }

  @override
  void dispose() {
    widget.fields.removeListener(_update);
    _route?.unregisterPopEntry(this);
    _hold?._inputs.remove(this);
    canPopNotifier.dispose();
    super.dispose();
  }

  void _update() => canPopNotifier.value = !widget.isUnsaved();

  @override
  void onPopInvoked(bool didPop) => throw UnimplementedError();

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (!didPop && !canPopNotifier.value) unawaited(_goBack());
  }

  Future<void> _goBack() async {
    final navigator = Navigator.of(context);
    // Once more, now that nothing holds the page.
    if (await _mayDrop() && mounted) await navigator.maybePop();
  }

  Future<bool> _mayDrop() async {
    if (canPopNotifier.value) return true;
    final ask = ++_asks;
    final drops = await (_question ??= _ask());
    // The newest way out counts.
    return drops && ask == _asks;
  }

  Future<bool> _ask() async {
    try {
      final drops = await showDialog<bool>(
        context: context,
        builder: (_) => const _Question(),
      );
      if (drops != true) return false;
      if (mounted) {
        widget.onDrop();
        _update();
      }
      return true;
    } finally {
      _question = null;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _Question extends StatelessWidget {
  const _Question();

  @override
  Widget build(BuildContext context) => ScrollingDialog(
    title: Semantics(header: true, child: const Text(unsavedInputTitle)),
    content: const Text(unsavedInputBody),
    actions: [
      TextButton(
        key: unsavedInputLeaveKey,
        style: TextButton.styleFrom(minimumSize: _minTarget),
        onPressed: () => Navigator.of(context).pop(true),
        child: const Text(unsavedInputLeave),
      ),
      FilledButton(
        key: unsavedInputKeepKey,
        style: FilledButton.styleFrom(minimumSize: _minTarget),
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text(unsavedInputKeep),
      ),
    ],
  );
}

/// What holds the pages of one route: the [UnsavedInput]s in them.
class PageHold {
  final _inputs = <_UnsavedInputState>{};

  /// Whether leaving would drop something.
  bool get isHolding => _inputs.any((input) => !input.canPopNotifier.value);

  /// Asks, if need be, whether the page may be left.
  Future<bool> mayLeave() async {
    for (final input in [..._inputs]) {
      if (input.mounted && !await input._mayDrop()) return false;
    }
    return true;
  }

  static PageHold? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PageHoldScope>()?.hold;
}

/// Gives a page the [hold] of its route.
class PageHoldScope extends InheritedWidget {
  const PageHoldScope({required this.hold, required super.child, super.key});

  final PageHold hold;

  @override
  bool updateShouldNotify(PageHoldScope old) => hold != old.hold;
}

/// The swipe back of iOS on a page that is held: the system's own is off then,
/// so that the page is not pulled away, and this one asks. Around the whole
/// page, for the swipe starts at its edge.
class HeldPageSwipe extends StatefulWidget {
  const HeldPageSwipe({required this.child, this.isEnabled = true, super.key});

  /// Whether the page could be swiped away if nothing held it.
  final bool isEnabled;
  final Widget child;

  @override
  State<HeldPageSwipe> createState() => _HeldPageSwipeState();
}

class _HeldPageSwipeState extends State<HeldPageSwipe> {
  /// As wide as the one of `CupertinoPageRoute`.
  static const double _edge = 20;

  late final _drag = HorizontalDragGestureRecognizer(debugOwner: this)
    ..onStart = ((_) => _moved = 0)
    ..onUpdate = ((details) => _moved += details.primaryDelta ?? 0)
    ..onEnd = _ended;
  double _moved = 0;

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent event) {
    if (widget.isEnabled && (PageHold.maybeOf(context)?.isHolding ?? false)) {
      _drag.addPointer(event);
    }
  }

  void _ended(DragEndDetails details) {
    final width = context.size?.width ?? double.infinity;
    final sign = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    final speed = sign * (details.primaryVelocity ?? 0) / width;
    // What takes a page away in `CupertinoPageRoute`.
    if (speed >= 1 || speed > -1 && sign * _moved / width > 0.5) {
      unawaited(Navigator.of(context).maybePop());
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      widget.child,
      if (Theme.of(context).platform == TargetPlatform.iOS)
        PositionedDirectional(
          start: 0,
          top: 0,
          bottom: 0,
          width: math.max(_edge, switch (Directionality.of(context)) {
            TextDirection.ltr => MediaQuery.paddingOf(context).left,
            TextDirection.rtl => MediaQuery.paddingOf(context).right,
          }),
          child: Listener(
            onPointerDown: _down,
            behavior: HitTestBehavior.translucent,
          ),
        ),
    ],
  );
}
