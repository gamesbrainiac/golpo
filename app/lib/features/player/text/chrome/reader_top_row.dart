import 'package:golpo/features/player/text/chrome/reader_chrome_text.dart';
import 'package:golpo/features/player/text/chrome/state_icon_button.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the chapter title in the chrome.
const readerChapterTitleKey = ValueKey('reader-chapter-title');

/// Key of the Contents button.
const readerContentsButtonKey = ValueKey('reader-contents-button');

/// Key of the Appearance button.
const readerAppearanceButtonKey = ValueKey('reader-appearance-button');

/// The least room for a title beside the buttons, before text scaling. With
/// less the buttons get a line of their own.
const double _minTitleWidth = 96;

/// The one row above the text: the chapter title, the ear, the position,
/// Contents and Appearance. In a narrow place or with large text the buttons
/// stand above the title, so that they are in reach without scrolling.
class ReaderTopRow extends StatelessWidget {
  const ReaderTopRow({
    required this.title,
    required this.onFullTitle,
    required this.ear,
    required this.position,
    required this.onContents,
    required this.onAppearance,
    super.key,
  });

  final String title;

  /// Shows a title that is cut off here.
  final VoidCallback onFullTitle;

  /// "Find my place", or null while it is switched off.
  final Widget? ear;

  /// The position button, or null until the chapter matches are known; its
  /// place is kept then.
  final Widget? position;
  final VoidCallback? onContents;
  final VoidCallback onAppearance;

  @override
  Widget build(BuildContext context) {
    final buttons = [
      ?ear,
      position ?? const SizedBox(width: topRowTarget),
      IconButton(
        key: readerContentsButtonKey,
        tooltip: readerContentsLabel,
        constraints: const BoxConstraints(
          minWidth: topRowTarget,
          minHeight: topRowTarget,
        ),
        onPressed: onContents,
        icon: const Icon(Icons.format_list_bulleted),
      ),
      IconButton(
        key: readerAppearanceButtonKey,
        tooltip: readerAppearanceLabel,
        constraints: const BoxConstraints(
          minWidth: topRowTarget,
          minHeight: topRowTarget,
        ),
        onPressed: onAppearance,
        icon: const Icon(Icons.text_fields),
      ),
    ];
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: GolpoSpacing.screenPadding,
        end: GolpoSpacing.xs,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final beside = box.maxWidth - buttons.length * topRowTarget;
          if (beside >=
              MediaQuery.textScalerOf(context).scale(_minTitleWidth)) {
            return ConstrainedBox(
              constraints: const BoxConstraints(minHeight: topRowTarget),
              child: Row(
                children: [
                  Expanded(
                    child: _Title(title, width: beside, onFull: onFullTitle),
                  ),
                  ...buttons,
                ],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(mainAxisAlignment: MainAxisAlignment.end, children: buttons),
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  end: GolpoSpacing.sm,
                  bottom: GolpoSpacing.xs,
                ),
                child: _Title(
                  title,
                  width: box.maxWidth - GolpoSpacing.sm,
                  onFull: onFullTitle,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The title; one that is cut off can be tapped to read all of it. A screen
/// reader always reads all of it.
///
/// Two lines are as high as the buttons beside it, so that the text below does
/// not move when the reader scrolls into a chapter with a longer title.
class _Title extends StatelessWidget {
  const _Title(this.title, {required this.width, required this.onFull});

  static const int _maxLines = 2;

  final String title;
  final double width;
  final VoidCallback onFull;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      title,
      key: readerChapterTitleKey,
      maxLines: _maxLines,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleMedium,
    );
    return Semantics(
      header: true,
      child: _isCut(context, text.style)
          ? InkWell(onTap: onFull, excludeFromSemantics: true, child: text)
          : text,
    );
  }

  bool _isCut(BuildContext context, TextStyle? style) {
    final painter = TextPainter(
      text: TextSpan(
        text: title,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: _maxLines,
      ellipsis: '\u2026',
    )..layout(maxWidth: width);
    final cut = painter.didExceedMaxLines;
    painter.dispose();
    return cut;
  }
}
