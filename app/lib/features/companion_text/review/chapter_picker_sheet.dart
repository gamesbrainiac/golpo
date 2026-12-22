/// The picker of the Review chapter matches screen (task 3.9): "No match" and
/// every text chapter in order, in a lazily built list. No drag, no reorder:
/// each entry is a button of at least 48 pt. Opens scrolled to the current
/// chapter or, for a row without one, the likely one.
library;

import 'dart:async';

import 'package:golpo/features/companion_text/review/review_strings.dart';
import 'package:golpo_core/golpo_core.dart' show MatchRow;
import 'package:material_ui/material_ui.dart';

/// What the picker answers: [noMatch] or a text chapter index.
final class ChapterChoice {
  /// "No match".
  const ChapterChoice.none() : text = null;

  /// Text chapter [text].
  const ChapterChoice.chapter(int this.text);

  /// The text chapter; null for "No match".
  final int? text;
}

const chapterPickerNoMatchKey = ValueKey('chapter-picker-no-match');

/// Key of the entry of text chapter [index].
ValueKey<String> chapterPickerEntryKey(int index) =>
    ValueKey('chapter-picker:$index');

const chapterPickerKey = ValueKey('chapter-picker');

const double _entryHeight = 56;

/// The text chapter a row without a match most likely belongs to: the one
/// after the nearest matched row above it (counting the rows between), else
/// the row's own number. One backward scan, no nested loops.
int likelyTextChapter(List<MatchRow> rows, int audio, int textCount) {
  if (textCount == 0) return 0;
  for (var i = audio - 1; i >= 0 && i < rows.length; i--) {
    final t = rows[i].text;
    if (t != null) return (t + (audio - i)).clamp(0, textCount - 1);
  }
  return audio.clamp(0, textCount - 1);
}

/// Opens the picker for audio chapter [audio] (0-based) and answers the
/// choice, or null when it was dismissed.
Future<ChapterChoice?> showChapterPicker(
  BuildContext context, {
  required int audio,
  required List<MatchRow> rows,
  required List<String> textTitles,
}) => showModalBottomSheet<ChapterChoice>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: false,
  builder: (context) =>
      ChapterPickerSheet(audio: audio, rows: rows, textTitles: textTitles),
);

/// The sheet's content.
class ChapterPickerSheet extends StatefulWidget {
  const ChapterPickerSheet({
    required this.audio,
    required this.rows,
    required this.textTitles,
    super.key,
  });

  final int audio;
  final List<MatchRow> rows;
  final List<String> textTitles;

  @override
  State<ChapterPickerSheet> createState() => _ChapterPickerSheetState();
}

class _ChapterPickerSheetState extends State<ChapterPickerSheet> {
  late final ScrollController _controller;
  late final Map<int, MatchRow> _usedBy;
  late final int? _current;
  late final int _focusIndex;
  final _focusKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _current = widget.rows[widget.audio].text;
    _usedBy = {
      for (final r in widget.rows)
        if (r.text != null && r.audio != widget.audio) r.text!: r,
    };
    _focusIndex =
        _current ??
        likelyTextChapter(widget.rows, widget.audio, widget.textTitles.length);
    // Entry 0 is "No match"; text chapter j is entry j + 1.
    _controller = ScrollController(
      initialScrollOffset: _focusIndex * _entryHeight,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _focusKey.currentContext;
      if (context == null || !_controller.hasClients) return;
      unawaited(
        Scrollable.ensureVisible(
          context,
          alignment: 0.3,
          duration: Duration.zero,
        ),
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.textTitles.length;
    final theme = Theme.of(context);
    return SafeArea(
      child: Column(
        key: chapterPickerKey,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Semantics(
              header: true,
              child: Text(
                '${ChapterReviewText.pickerTitle} for audio chapter '
                '${widget.audio + 1}',
                style: theme.textTheme.titleMedium,
              ),
            ),
          ),
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.7,
              ),
              child: ListView.builder(
                controller: _controller,
                itemCount: count + 1,
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return _Entry(
                      key: chapterPickerNoMatchKey,
                      label: ChapterReviewText.noMatch,
                      spoken: _current == null
                          ? '${ChapterReviewText.noMatch}, '
                                '${ChapterReviewText.pickerCurrent.toLowerCase()}'
                          : ChapterReviewText.noMatch,
                      selected: _current == null,
                      onTap: () =>
                          Navigator.of(context).pop(const ChapterChoice.none()),
                    );
                  }
                  final j = i - 1;
                  final title = widget.textTitles[j];
                  final other = _usedBy[j];
                  final note = j == _current
                      ? ChapterReviewText.pickerCurrent
                      : other == null
                      ? null
                      : ChapterReviewText.usedBy(
                          other.audio + 1,
                          manual: other.manual,
                        );
                  final entry = _Entry(
                    key: chapterPickerEntryKey(j),
                    label: title,
                    note: note,
                    spoken: [
                      ChapterReviewText.position(j, count, title),
                      ?note,
                    ].join(', '),
                    selected: j == _current,
                    onTap: () =>
                        Navigator.of(context).pop(ChapterChoice.chapter(j)),
                  );
                  return j == _focusIndex
                      ? KeyedSubtree(key: _focusKey, child: entry)
                      : entry;
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({
    required this.label,
    required this.spoken,
    required this.selected,
    required this.onTap,
    this.note,
    super.key,
  });

  final String label;
  final String? note;
  final String spoken;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: spoken,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _entryHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  child: selected
                      ? Icon(Icons.check, color: theme.colorScheme.primary)
                      : null,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: selected
                            ? theme.textTheme.bodyLarge?.copyWith(
                                fontWeight: FontWeight.w600,
                              )
                            : theme.textTheme.bodyLarge,
                      ),
                      if (note != null)
                        Text(note!, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
