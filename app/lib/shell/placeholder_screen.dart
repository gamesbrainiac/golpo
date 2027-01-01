import 'package:golpo/shell/short_window_scroll.dart';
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
    this.titleGap = 0,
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

  /// Extra room under the title row, above the first child; the screens with
  /// a round control in the row take 8, so that 10 points (not 2) stay
  /// between the control and the edge where the body scrolls away. Nothing
  /// when the title row is off.
  final double titleGap;
  final List<Widget> children;

  /// The least height, at 100 percent text, that the header and the fixed
  /// rows above the body leave room for (the body takes the rest). The
  /// layout never gets less than this scaled by the user's text size: a
  /// shorter window (a phone on its side with the mini player) scrolls the
  /// whole screen instead of overflowing. The body keeps a bounded height
  /// either way, so a list in it stays lazy and scrolls by itself.
  static const double minHeight = 140;

  static const double _padding = 16;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // What the mini player covers: the content goes on under it to the edge
    // and is told so as its bottom padding, the screen's own padding included.
    // Without it the content ends above the system bar and the padding.
    final covered = media.padding.bottom > media.viewPadding.bottom
        ? media.padding.bottom
        : 0.0;
    final inset = covered == 0 ? 0.0 : covered + _padding;
    return SafeArea(
      bottom: covered == 0,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          _padding,
          _padding,
          _padding,
          covered == 0 ? _padding : 0,
        ),
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(padding: EdgeInsets.only(bottom: inset)),
            child: ShortWindowScroll(
              minHeight:
                  media.textScaler.scale(minHeight) +
                  (showTitle ? titleGap : 0) +
                  inset,
              covered: inset,
              child: _column(context),
            ),
          ),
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
                  // Its own node: a control after the title must not make
                  // the heading one with the field below.
                  container: true,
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
        if (showTitle && titleGap > 0) SizedBox(height: titleGap),
        ...children,
      ],
    );
  }
}
