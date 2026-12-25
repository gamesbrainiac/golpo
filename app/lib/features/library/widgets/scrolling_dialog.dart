import 'package:material_ui/material_ui.dart';

/// Windows shorter than this (logical points) are landscape phones.
const _shortWindowHeight = 500.0;

/// A dialog with a title, a body and buttons that never overflows.
///
/// In a window of ordinary height it is a plain [AlertDialog] (its body
/// scrolls, its buttons are pinned). In a short window (a landscape phone) an
/// [AlertDialog] has no room left for its body between a title and pinned
/// buttons once the on-screen keyboard is up, so the whole dialog (title,
/// body and buttons) scrolls as one instead and the buttons are reached by
/// scrolling.
class ScrollingDialog extends StatelessWidget {
  const ScrollingDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
  });

  final Widget title;
  final Widget content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    // The window size, not the keyboard: opening the keyboard must not swap
    // the layout under the text field (it would lose focus and close it).
    final compact = MediaQuery.sizeOf(context).height < _shortWindowHeight;
    if (!compact) {
      return AlertDialog(
        scrollable: true,
        title: title,
        content: content,
        actions: actions,
      );
    }
    final theme = Theme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 8),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DefaultTextStyle(
              style: theme.textTheme.titleLarge ?? const TextStyle(),
              child: title,
            ),
            const SizedBox(height: 12),
            content,
            const SizedBox(height: 8),
            Wrap(alignment: WrapAlignment.end, spacing: 8, children: actions),
          ],
        ),
      ),
    );
  }
}
