import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// "Listen from this chapter" and the note for a text chapter without audio
// (add-companion-texts task 3.12, spec "Listen from this chapter" and
// "Unmatched chapters"). One strip under the follow indicator shows either
// the action or the note, never both, so the chrome grows by one row at most.

/// Key of the "Listen from this chapter" button.
const listenFromChapterKey = ValueKey('listen-from-chapter');

/// Key of the note for a text chapter without an audio match.
const noAudioNoteKey = ValueKey('no-audio-note');

/// The action's visible label.
const String listenFromChapterLabel = 'Listen from this chapter';

/// The note shown for a text chapter that has no audio chapter.
const String noMatchingAudioNote = 'No matching audio chapter';

/// The smallest touch target.
const double _minTarget = 44;

/// What the strip shows for the text chapter in view.
sealed class ListenFromOffer {
  const ListenFromOffer();
}

/// Nothing: matches or the playing chapter are not known, the text chapter
/// is the one being played, or the audio would not be this book's.
final class ListenFromNothing extends ListenFromOffer {
  const ListenFromNothing();
}

/// The action, for [audioChapter].
final class ListenFromAction extends ListenFromOffer {
  const ListenFromAction(this.audioChapter);
  final int audioChapter;
}

/// The note: the text chapter has no audio chapter.
final class ListenFromUnmatched extends ListenFromOffer {
  const ListenFromUnmatched();
}

/// Decides the strip for the text chapter [shown], with [playing] the audio
/// chapter being played and [matches] the chapter matches (null: not known
/// yet, so nothing flashes).
ListenFromOffer listenFromOffer({
  required int? shown,
  required int? playing,
  required FollowMatches? matches,
}) {
  if (shown == null || matches == null) return const ListenFromNothing();
  final audio = matches.audioFor(shown);
  if (audio == null) return const ListenFromUnmatched();
  if (playing == null || matches.textFor(playing) == shown) {
    return const ListenFromNothing();
  }
  return ListenFromAction(audio);
}

/// The action button; [chapterLabel] names the text chapter for screen
/// readers ("Chapter 3, The Garden").
class ListenFromChapterButton extends StatelessWidget {
  const ListenFromChapterButton({
    super.key,
    required this.chapterLabel,
    required this.onTap,
  });

  final String chapterLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      button: true,
      label: '$listenFromChapterLabel, $chapterLabel',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(_minTarget / 2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _minTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Row(
              children: [
                Icon(
                  Icons.headphones,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    listenFromChapterLabel,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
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
