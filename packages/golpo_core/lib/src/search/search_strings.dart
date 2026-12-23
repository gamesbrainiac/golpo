/// Every user-facing string of the search domain, in one place.
library;

import '../plugins/contracts/contracts.dart';

/// The words the Search tab shows and speaks for the domain types. No string
/// here ever contains a currency amount: prices are never displayed.
abstract final class SearchStrings {
  /// Badge of a book already in the library.
  static const play = 'Play';

  /// Badge of an `owned` availability.
  static const owned = 'Owned';

  /// Badge of a `free` availability.
  static const free = 'Free';

  /// Badge of a text result (spoken as [freeTextSpoken]).
  static const freeText = 'Free text';

  /// How a screen reader says [freeText].
  static const freeTextSpoken = 'free text';

  /// Format names of a text result, in the words of the row.
  static String formatName(TextFormat format) => switch (format) {
    TextFormat.epub => 'EPUB',
    TextFormat.mobi => 'MOBI',
    TextFormat.txt => 'TXT',
  };

  static const _languageNames = {
    'ar': 'Arabic',
    'bn': 'Bengali',
    'ca': 'Catalan',
    'cs': 'Czech',
    'da': 'Danish',
    'de': 'German',
    'el': 'Greek',
    'en': 'English',
    'eo': 'Esperanto',
    'es': 'Spanish',
    'fi': 'Finnish',
    'fr': 'French',
    'he': 'Hebrew',
    'hi': 'Hindi',
    'hu': 'Hungarian',
    'it': 'Italian',
    'ja': 'Japanese',
    'ko': 'Korean',
    'la': 'Latin',
    'nl': 'Dutch',
    'no': 'Norwegian',
    'pl': 'Polish',
    'pt': 'Portuguese',
    'ru': 'Russian',
    'sv': 'Swedish',
    'tr': 'Turkish',
    'uk': 'Ukrainian',
    'zh': 'Chinese',
  };

  /// The name a screen shows and reads for a BCP 47 [tag] ("en" is
  /// "English"; "pt-BR" is "Portuguese": the region is not said). Null for a
  /// missing, empty or unknown tag, so the caller leaves the language out
  /// and never speaks a raw tag.
  static String? languageName(String? tag) {
    if (tag == null) return null;
    final primary = tag.split(RegExp('[-_]')).first.toLowerCase();
    return _languageNames[primary];
  }

  /// The name of the text section of a plugin that also has an audiobook
  /// section: "Project Gutenberg texts".
  static String textSection(String pluginName) => '$pluginName texts';

  /// Name of the library section and source.
  static const libraryName = 'In your library';

  /// How a screen reader says the exact-match badge ("In your library").
  static const inLibrarySpoken = 'already in your library';

  /// The hint of a plugin result that only matches a book by title and author.
  static const possiblyInLibrary = 'Possibly in your library';

  /// How a screen reader says [possiblyInLibrary].
  static const possiblyInLibrarySpoken = 'possibly already in your library';

  /// Badge of a credit cost: "1 credit", "2 credits".
  static String credits(int count) =>
      count == 1 ? '1 credit' : '$count credits';

  /// Joins the authors of a row for display and speech.
  static String people(List<String> names) => names.join(' and ');

  /// The separator of the spoken row label.
  static const spokenSeparator = ', ';

  /// Message of a section whose source missed the per-source deadline.
  static const takingTooLong = 'Taking too long';

  /// The retry action of a failed or timed-out section.
  static const tryAgain = 'Try again';

  /// The footer action that loads the next page of a section.
  static const showMore = 'Show more';

  /// The footer message while the next page loads.
  static const loadingMore = 'Loading more';

  /// The footer message after a failed page load.
  static const couldNotLoadMore = 'Could not load more';

  /// The banner shown while the device is offline.
  static const offlineBanner = 'You are offline. Showing your library only.';

  /// Message of an offline section.
  static const offline = 'Offline';

  /// Message of a section whose plugin needs signing in.
  static String signInTo(String name) => 'Sign in to search $name';

  /// Message of a failed section, attributed to the source.
  static String couldNotSearch(String name) => '$name could not be searched';

  /// Message of a section whose answer held nothing readable.
  static String unreadable(String name) =>
      '$name returned results Golpo could not read';

  /// Message of a rate-limited section: "Try again in a minute".
  static String tryAgainIn(int? seconds) {
    if (seconds == null || seconds >= 45 && seconds <= 90) {
      return 'Try again in a minute';
    }
    if (seconds < 45) {
      return 'Try again in ${seconds < 1 ? 1 : seconds} '
          '${seconds == 1 ? 'second' : 'seconds'}';
    }
    final minutes = (seconds / 60).ceil();
    return 'Try again in $minutes minutes';
  }
}
