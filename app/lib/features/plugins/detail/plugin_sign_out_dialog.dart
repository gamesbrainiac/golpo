import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the sign-out confirmation's parts, for tests.
const signOutDialogKey = ValueKey('plugin-sign-out-dialog');
const signOutCancelKey = ValueKey('plugin-sign-out-cancel');
const signOutConfirmKey = ValueKey('plugin-sign-out-confirm');

const double _minTarget = 48;

/// Asks "Sign out of NAME?". Resolves true only when Sign out is tapped; Cancel,
/// the barrier and back resolve false. Focus starts on Cancel, the safe action.
Future<bool> confirmPluginSignOut(
  BuildContext context, {
  required String name,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => _SignOutDialog(name: name),
  );
  return result ?? false;
}

class _SignOutDialog extends StatefulWidget {
  const _SignOutDialog({required this.name});

  final String name;

  @override
  State<_SignOutDialog> createState() => _SignOutDialogState();
}

class _SignOutDialogState extends State<_SignOutDialog> {
  bool _closing = false;

  // A second tap on either button (a double tap) must not pop the route twice:
  // the first one wins.
  void _close({required bool confirmed}) {
    if (_closing) return;
    _closing = true;
    Navigator.of(context).pop(confirmed);
  }

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    return AlertDialog(
      key: signOutDialogKey,
      title: Text(signOutDialogTitle(widget.name)),
      // Title and text scroll together, so a long plugin name at a large text
      // size cannot push the buttons off the screen.
      scrollable: true,
      content: const Text(signOutDialogBody),
      actions: [
        TextButton(
          key: signOutCancelKey,
          autofocus: true,
          style: TextButton.styleFrom(
            minimumSize: const Size(_minTarget, _minTarget),
          ),
          onPressed: () => _close(confirmed: false),
          child: const Text(signOutCancelLabel),
        ),
        FilledButton(
          key: signOutConfirmKey,
          style: FilledButton.styleFrom(
            minimumSize: const Size(_minTarget, _minTarget),
            backgroundColor: palette.danger,
            foregroundColor: palette.onAccent,
          ),
          onPressed: () => _close(confirmed: true),
          child: const Text(signOutLabel),
        ),
      ],
    );
  }
}
