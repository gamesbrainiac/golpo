import 'package:material_ui/material_ui.dart';

/// The widest a player sheet gets, so on a tablet it is a centred panel and
/// not a bar across the whole window.
const double playerSheetMaxWidth = 640;

/// Windows shorter than this (logical points) are landscape phones: a sheet
/// may use all the height it is given instead of a share of it.
const double _shortWindowHeight = 500;

/// Whether the window is short (a landscape phone): a sheet then has room for
/// little more than a few rows, so its footer scrolls with its list.
bool playerSheetIsShort(BuildContext context) =>
    MediaQuery.sizeOf(context).height < _shortWindowHeight;

/// The tallest a sheet's own list or body may be in this window: all of the
/// height in a short (landscape) window, otherwise 70 percent of it.
double playerSheetMaxHeight(BuildContext context) {
  final height = MediaQuery.sizeOf(context).height;
  return playerSheetIsShort(context) ? height : height * 0.7;
}

/// Opens [builder] as the one kind of modal sheet the player uses: chapter
/// list, speed picker, sleep timer, bookmarks and queue.
///
/// - Scroll controlled and on the root navigator (the pattern of DBR-601: a
///   sheet on a nested navigator is already shrunk by the shell's keyboard
///   resize and its own keyboard padding then left it with no height).
/// - [PlayerSheetFrame] handles the keyboard and the system insets once, so
///   the sheet bodies add neither.
/// - Capped at [playerSheetMaxWidth] and centred on wide windows.
///
/// The route is not tied to the window size, so rotating the device keeps it
/// (and the state of the widgets in it) open.
Future<void> showPlayerSheet(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    useRootNavigator: true,
    constraints: const BoxConstraints(maxWidth: playerSheetMaxWidth),
    builder: (context) => PlayerSheetFrame(child: builder(context)),
  );
}

/// Pads a sheet body above the on-screen keyboard, or above the gesture bar
/// when there is no keyboard (the sheet's own safe area covers the top and
/// the sides), exactly once.
class PlayerSheetFrame extends StatelessWidget {
  const PlayerSheetFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    final bottom = keyboard > 0 ? keyboard : media.padding.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: MediaQuery.removePadding(
        context: context,
        removeBottom: true,
        child: child,
      ),
    );
  }
}
