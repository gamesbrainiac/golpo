import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/text_metrics.dart';
import 'package:material_ui/material_ui.dart';

/// Why a book is highlighted in the library. Said in words to a screen
/// reader and, while audio plays, shown by a sound symbol, so the state never
/// depends on the colour alone.
enum BookHighlight {
  /// Audio of the book is playing.
  playing('Playing'),

  /// The book is in the player but silent, or is the last one listened to.
  continueListening('Continue listening');

  const BookHighlight(this.spoken);

  /// What a screen reader hears before the title.
  final String spoken;

  /// [title] as a screen reader hears it.
  String label(String title) => '$spoken: $title';
}

/// Key of the sound symbol beside the percentage of the playing book.
const nowPlayingSymbolKey = ValueKey('now-playing-symbol');

/// The sound symbol: three bars. The tile says "Playing" in its label.
class NowPlayingSymbol extends StatelessWidget {
  const NowPlayingSymbol({super.key = nowPlayingSymbolKey});

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    // No higher than the line of text it stands on, so the title under it
    // starts at the height of its neighbours' titles.
    return Icon(
      Icons.equalizer,
      size: lineHeightOf(context, Theme.of(context).textTheme.bodySmall),
      color: palette.onPlaying,
    );
  }
}
