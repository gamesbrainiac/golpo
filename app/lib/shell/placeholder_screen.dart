import 'package:material_ui/material_ui.dart';

/// Temporary screen body: a heading with the tab's title. Feature changes
/// replace the screens that use it.
class PlaceholderScreen extends StatelessWidget {
  const PlaceholderScreen({
    super.key,
    required this.title,
    this.children = const [],
    this.leading,
    this.trailing,
    this.titleMaxLines,
    this.showTitle = true,
  });

  final String title;

  /// A control before the title, such as a back button.
  final Widget? leading;

  /// A control after the title, such as an add button.
  final Widget? trailing;

  /// Lines the title may take before it is cut with an ellipsis; any number
  /// of lines when null.
  final int? titleMaxLines;

  /// Whether the title row shows; a screen that needs the room (search with
  /// the on-screen keyboard up) turns it off.
  final bool showTitle;
  final List<Widget> children;

  /// The least height, at 100 percent text, that the header and the fixed
  /// rows above the body leave room for (the body takes the rest). The
  /// layout never gets less than this scaled by the user's text size: a
  /// shorter window (a phone on its side with the mini player) scrolls the
  /// whole screen instead of overflowing. The body keeps a bounded height
  /// either way, so a list in it stays lazy and scrolls by itself.
  static const double minHeight = 140;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final column = _column(context);
            final floor = MediaQuery.textScalerOf(context).scale(minHeight);
            if (constraints.maxHeight >= floor) return column;
            return SingleChildScrollView(
              child: SizedBox(height: floor, child: column),
            );
          },
        ),
      ),
    );
  }

  Widget _column(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showTitle)
          Row(
            children: [
              ?leading,
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: titleMaxLines,
                    overflow: titleMaxLines == null
                        ? null
                        : TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
        ...children,
      ],
    );
  }
}
