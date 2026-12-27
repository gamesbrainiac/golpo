import 'package:golpo/features/plugins/log/plugin_log_text.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:material_ui/material_ui.dart';

const logDialogKey = ValueKey('plugin-log-dialog');
const logDialogCancelKey = ValueKey('plugin-log-dialog-cancel');
const logDialogConfirmKey = ValueKey('plugin-log-dialog-confirm');

/// Asks before the log is cleared.
Future<bool> confirmClearLog(BuildContext context) => _ask(
  context,
  title: logClearTitle,
  body: logClearBody,
  confirm: logClearLabel,
  destructive: true,
);

/// Warns before contents of the detailed log are exported.
Future<bool> confirmPersonalExport(BuildContext context) => _ask(
  context,
  title: logPersonalTitle,
  body: logPersonalBody,
  confirm: logPersonalExportLabel,
);

/// Warns before contents of the detailed log are copied.
Future<bool> confirmPersonalCopy(BuildContext context) => _ask(
  context,
  title: logPersonalTitle,
  body: logPersonalBody,
  confirm: logPersonalCopyLabel,
);

/// True only when [confirm] is tapped; Cancel (which has the focus first),
/// the barrier and back are false.
Future<bool> _ask(
  BuildContext context, {
  required String title,
  required String body,
  required String confirm,
  bool destructive = false,
}) async {
  const size = Size(48, 48);
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) {
      final palette =
          Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
      return AlertDialog(
        key: logDialogKey,
        title: Text(title),
        // Title and text scroll together, so the buttons stay on the screen
        // at any text size.
        scrollable: true,
        content: Text(body),
        actions: [
          TextButton(
            key: logDialogCancelKey,
            autofocus: true,
            style: TextButton.styleFrom(minimumSize: size),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(logCancelLabel),
          ),
          FilledButton(
            key: logDialogConfirmKey,
            style: destructive
                ? FilledButton.styleFrom(
                    minimumSize: size,
                    backgroundColor: palette.danger,
                    foregroundColor: palette.onAccent,
                  )
                : FilledButton.styleFrom(minimumSize: size),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(confirm),
          ),
        ],
      );
    },
  );
  return answer ?? false;
}
