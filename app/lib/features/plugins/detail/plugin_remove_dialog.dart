import 'dart:async';

import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the confirmation's parts, for tests.
const removeDialogKey = ValueKey('plugin-remove-dialog');
const removeCancelKey = ValueKey('plugin-remove-cancel');
const removeConfirmKey = ValueKey('plugin-remove-confirm');
const removeDownloadsKey = ValueKey('plugin-remove-downloads');

/// How long Remove stays disabled after the dialog appears, so a tap meant
/// for whatever was under the finger (a double tap on the Remove button
/// that opened it) cannot confirm. Same value as the spend confirmation.
const Duration removeConfirmArmDelay = Duration(milliseconds: 600);

const double _minTarget = 48;

/// Asks "Remove NAME?". Resolves true only when Remove is tapped (after
/// [removeConfirmArmDelay]); Cancel, the barrier and back resolve false.
/// Focus starts on Cancel. Remove can be confirmed once.
Future<bool> confirmPluginRemoval(
  BuildContext context, {
  required String name,
  required bool hasAccount,
  int inProgressDownloads = 0,
  Duration armDelay = removeConfirmArmDelay,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => _RemoveDialog(
      name: name,
      hasAccount: hasAccount,
      inProgress: inProgressDownloads,
      armDelay: armDelay,
    ),
  );
  return result ?? false;
}

class _RemoveDialog extends StatefulWidget {
  const _RemoveDialog({
    required this.name,
    required this.hasAccount,
    required this.inProgress,
    required this.armDelay,
  });

  final String name;
  final bool hasAccount;
  final int inProgress;
  final Duration armDelay;

  @override
  State<_RemoveDialog> createState() => _RemoveDialogState();
}

class _RemoveDialogState extends State<_RemoveDialog> {
  Timer? _arm;
  bool _armed = false;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    if (widget.armDelay <= Duration.zero) {
      _armed = true;
    } else {
      _arm = Timer(widget.armDelay, () {
        if (mounted) setState(() => _armed = true);
      });
    }
  }

  @override
  void dispose() {
    _arm?.cancel();
    super.dispose();
  }

  void _close({required bool confirmed}) {
    if (_closing) return;
    _closing = true;
    _arm?.cancel();
    Navigator.of(context).pop(confirmed);
  }

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    return AlertDialog(
      key: removeDialogKey,
      title: Text(removeDialogTitle(widget.name)),
      // Title and text scroll together, so a long plugin name at a large text
      // size cannot push the buttons off the screen.
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(removeDialogBody(hasAccount: widget.hasAccount)),
          if (removeDownloadsSentence(widget.inProgress) case final s?) ...[
            const SizedBox(height: 12),
            Text(s, key: removeDownloadsKey),
          ],
        ],
      ),
      actions: [
        TextButton(
          key: removeCancelKey,
          autofocus: true,
          style: TextButton.styleFrom(
            minimumSize: const Size(_minTarget, _minTarget),
          ),
          onPressed: () => _close(confirmed: false),
          child: const Text(removeCancelLabel),
        ),
        FilledButton(
          key: removeConfirmKey,
          style: FilledButton.styleFrom(
            minimumSize: const Size(_minTarget, _minTarget),
            backgroundColor: palette.danger,
            foregroundColor: palette.onAccent,
          ),
          onPressed: _armed && !_closing ? () => _close(confirmed: true) : null,
          child: const Text(removeConfirmLabel),
        ),
      ],
    );
  }
}
