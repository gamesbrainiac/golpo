import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Whether the app itself has to offer a way out of the on-screen keyboard:
/// iPhone and iPad have no back gesture or key that closes it, and Flutter
/// leaves the focus in the field there (Android closes it with back).
final keyboardNeedsAWayOutProvider = Provider<bool>(
  (ref) => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS,
);

/// Closes the on-screen keyboard of iPhone and iPad when the user touches or
/// drags something outside the text field, for EVERY text field of the app:
/// it sits above the root navigator, so screens, sheets and dialogs are all
/// below it, and no field has to do anything.
///
/// - The keyboard closes when the finger is LIFTED, not when it lands. The
///   lift reaches this action before the tapped control's own `onTap`, and the
///   focus changes only after both, so a result, a button or a chip acts at
///   the first touch, before the layout moves. Another text field belongs to
///   the same tap region: moving to it is not a touch outside.
/// - A list that is dragged closes it as soon as it scrolls. The scrolling of
///   the text inside a field does not count.
/// - VoiceOver and Switch Control press a control without a finger. Flutter
///   reports only the "down" half of such a press, so that half counts.
/// - Only while the keyboard takes room on the screen, the same condition that
///   hides the navigation bar (`AppShell`): with a hardware keyboard a touch
///   leaves the focus in the field, as Flutter has it.
///
/// On every other platform, and for a mouse or a pencil, Flutter's own rule
/// stays.
class KeyboardDismissal extends ConsumerStatefulWidget {
  const KeyboardDismissal({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<KeyboardDismissal> createState() => _KeyboardDismissalState();
}

class _KeyboardDismissalState extends ConsumerState<KeyboardDismissal> {
  late final _actions = <Type, Action<Intent>>{
    EditableTextTapOutsideIntent: _TouchDownOutside(_active),
    EditableTextTapUpOutsideIntent: _TouchUpOutside(_active),
  };

  bool _active() =>
      mounted &&
      ref.read(keyboardNeedsAWayOutProvider) &&
      View.of(context).viewInsets.bottom > 0;

  bool _onScroll(ScrollUpdateNotification notification) {
    // Without drag details nobody's finger scrolls (a jump to the cursor).
    if (notification.dragDetails == null || !_active()) return false;
    final scrolled = notification.context;
    if (scrolled == null || _inTextField(scrolled)) return false;
    final focus = FocusManager.instance.primaryFocus;
    final focused = focus?.context;
    if (focused != null && _inTextField(focused)) focus!.unfocus();
    return false;
  }

  static bool _inTextField(BuildContext context) =>
      context.findAncestorStateOfType<EditableTextState>() != null;

  @override
  Widget build(BuildContext context) => Actions(
    actions: _actions,
    child: NotificationListener<ScrollUpdateNotification>(
      onNotification: _onScroll,
      child: widget.child,
    ),
  );
}

class _TouchDownOutside extends Action<EditableTextTapOutsideIntent> {
  _TouchDownOutside(this._active);

  final bool Function() _active;

  @override
  void invoke(EditableTextTapOutsideIntent intent) {
    final event = intent.pointerDownEvent;
    // Real pointers are numbered from 1; the event Flutter makes up for a
    // press of an assistive technology has none, and no "up" follows it.
    if (event.pointer == 0 &&
        event.kind == PointerDeviceKind.touch &&
        _active()) {
      intent.focusNode.unfocus();
    } else {
      callingAction?.invoke(intent);
    }
  }
}

class _TouchUpOutside extends Action<EditableTextTapUpOutsideIntent> {
  _TouchUpOutside(this._active);

  final bool Function() _active;

  @override
  void invoke(EditableTextTapUpOutsideIntent intent) {
    if (intent.pointerUpEvent.kind == PointerDeviceKind.touch && _active()) {
      intent.focusNode.unfocus();
    } else {
      callingAction?.invoke(intent);
    }
  }
}
