import 'package:golpo/shell/shell_layout.dart';
import 'package:material_ui/material_ui.dart';

/// Widest the import dialogs grow in landscape and on the tablet.
const importModalMaxWidth = 440.0;

/// Minimum size of a tap target.
const importModalTarget = 44.0;

/// Shows an import dialog the way the progress sheet does: a bottom sheet in
/// portrait, a centred card of bounded width where the shell uses the rail
/// (landscape and the tablet).
///
/// It opens on the root navigator, so it is on top of the shell, of any other
/// import modal (the progress sheet) and of whichever tab is showing.
/// [dismissible] false means only an explicit choice closes it (no barrier
/// tap, no swipe); system back is then the content's own business.
Future<T?> showImportModal<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool dismissible = true,
}) {
  if (ShellLayout.useRail(MediaQuery.sizeOf(context))) {
    return showDialog<T>(
      context: context,
      barrierDismissible: dismissible,
      builder: (context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: importModalMaxWidth),
          child: builder(context),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    isDismissible: dismissible,
    enableDrag: dismissible,
    showDragHandle: dismissible,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (context) => SafeArea(child: builder(context)),
  );
}
