import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The smallest touch target of the buttons in the top row.
const double topRowTarget = 48;

/// The red of "not found" on an icon of the top row. The dark theme's error
/// colour is a pale pink made for text; an icon that says its state by its
/// colour has to be plainly red.
Color topRowRed(ColorScheme scheme) => scheme.brightness == Brightness.dark
    ? const Color(0xFFFF5546)
    : scheme.error;

/// An icon button of the Text tab's top row that shows a state
/// (locate-by-listening task 6.4): by its colour and by the shape of its
/// icon, and in words in its tooltip and to a screen reader.
///
/// With [onExplain] a long press, the context menu key or Shift+F10 says why
/// the state is what it is. A disabled button does that on a tap as well: it
/// is the one thing it still can do.
class StateIconButton extends StatelessWidget {
  const StateIconButton({
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.label,
    required this.onPressed,
    this.toggled,
    this.onExplain,
    this.actions = const {},
    super.key,
  });

  final Widget icon;
  final Color color;

  /// Name and state.
  final String tooltip;

  /// The spoken name.
  final String label;
  final bool? toggled;

  /// Null while the button is disabled.
  final VoidCallback? onPressed;
  final VoidCallback? onExplain;

  /// More actions for a screen reader.
  final Map<CustomSemanticsAction, VoidCallback> actions;

  @override
  Widget build(BuildContext context) {
    final explain = onExplain;
    final button = IconButton(
      color: color,
      constraints: const BoxConstraints(
        minWidth: topRowTarget,
        minHeight: topRowTarget,
      ),
      onPressed: onPressed ?? explain,
      icon: icon,
    );
    return Semantics(
      container: true,
      button: true,
      enabled: onPressed != null,
      toggled: toggled,
      label: label,
      onTap: onPressed,
      customSemanticsActions: actions,
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        triggerMode: explain == null
            ? TooltipTriggerMode.longPress
            : TooltipTriggerMode.manual,
        child: explain == null
            ? button
            : CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.contextMenu):
                      explain,
                  const SingleActivator(LogicalKeyboardKey.f10, shift: true):
                      explain,
                },
                child: GestureDetector(onLongPress: explain, child: button),
              ),
      ),
    );
  }
}
