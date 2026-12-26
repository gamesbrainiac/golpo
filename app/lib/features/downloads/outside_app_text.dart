/// The one rule for what a download may show outside the app (task 3.30 of
/// add-search-and-downloads; spec "Download finished and needs-attention
/// notifications", scenario "No private content on the lock screen").
///
/// What may be shown there: a title, counts, sizes, a percent, a time left and
/// Golpo's own fixed words. Never an account name, address, URL, host,
/// provider key, token, file path, plugin id, item id, an error text from a
/// plugin or a server, or credit or price information.
///
/// The rule has two halves, both here:
///
/// * Names that come from outside ([title], [name]) are made plain: control
///   characters, line breaks and bidi overrides go (the Downloads tab's
///   [DownloadsText.plain]), then every word that is, or holds, an address, a
///   link, an e-mail, a path or a `name=value` pair is dropped, then the rest
///   is cut and an empty result becomes a fixed word.
/// * Words that are Golpo's own are built from codes ([DownloadsText.attentionFor]
///   and the fixed strings), never from a plugin's or a server's message.
///
/// Every surface sends its text through [line] at the point where it leaves
/// the app: the Android summary and the Live Activity state in `toChannel`,
/// every local notification in `LocalDownloadNotifier.post`. A new surface or
/// field that skips it is caught by `notification_privacy_test.dart`. The
/// native sides filter a title once more (`NotificationText.safe` in
/// `QueueNotification.kt`, `DownloadActivityState.safeTitle` in Swift); the
/// patterns there are this file's.
library;

import 'package:golpo/features/downloads/downloads_policy.dart';
import 'package:golpo/features/downloads/downloads_text.dart';

/// See the library comment.
abstract final class OutsideAppText {
  /// What an empty title becomes.
  static const fallbackTitle = 'Audiobook';

  /// What an empty line becomes.
  static const fallbackLine = 'Golpo';

  /// The longest line of any notification, in code points.
  static const maxLineChars = 400;

  /// The longest book title inside a button's text ("Pause Dracula").
  static const maxButtonTitleChars = 24;

  // A word that is, or holds, a link: a scheme, `www.`, a query, or a
  // `name=value` pair (a token in any form).
  static const _link =
      r'\S*(?:[a-z][a-z0-9+.-]*://|www\.|[?&#]\S*=|'
      r'\b(?:token|key|apikey|api_key|auth\w*|sig\w*|bearer)\s*[=:])\S*';

  // An e-mail address.
  static const _email = r'\S+@\S+\.\S+';

  // A host name: one that ends in a well-known top-level name, or any dotted
  // name with a port or a path. "Mr.Hyde" and "Vol.2" stay.
  static const _host =
      r'\S*\b(?:[a-z0-9-]+\.)+'
      r'(?:com|net|org|io|app|dev|info|biz|co|me|tv|xyz|ru|cn|uk|de|fr|nl|eu|st|ws|tk|pw|su|ai|gg|vip|pro|club|fun|live|space|store|shop|tech|win|work|world|zone|jp|br|au|ca|es|pl|se|ch|cz|'
      r'us|cc|to|ly|site|online|top|cloud|link|click|download|stream)\b\S*|'
      r'\S*\b(?:[a-z0-9-]+\.)+[a-z]{2,}(?::\d{2,5}|/)\S*';

  // An IPv4 address, with or without a port.
  static const _ip = r'\S*\b\d{1,3}(?:\.\d{1,3}){3}\b\S*';

  // A file path: absolute or home-relative with a second part, or a drive.
  static const _path = r'(?:^|\s)(?:~|\.{1,2})?/[^\s/]+/\S*|\b[a-z]:\\\S*';

  static final _dropped = RegExp(
    '$_link|$_email|$_host|$_ip|$_path',
    caseSensitive: false,
  );

  /// The longest word looked at: a longer one is cut (the patterns above
  /// back-track, and a 5000-letter "word" must not stall a notification).
  static const _maxWordChars = 201;

  /// [text] as one plain line with every address-like word removed, not cut
  /// and not given a fallback. Idempotent.
  static String _clean(String text) {
    final words = <String>[];
    for (final word in DownloadsText.plain(text).split(' ')) {
      if (word.isEmpty) continue;
      final capped = word.length <= _maxWordChars
          ? word
          : word.substring(0, _maxWordChars);
      if (!_dropped.hasMatch(capped)) words.add(capped);
    }
    return DownloadsText.plain(words.join(' '));
  }

  /// A book title for outside the app: plain, free of address-like words, at
  /// most [DownloadsPolicy.maxTextChars] long, [fallbackTitle] when nothing
  /// is left.
  static String title(String raw) {
    final text = DownloadsText.clip(_clean(raw));
    return text.isEmpty ? fallbackTitle : text;
  }

  /// A plugin's display name for outside the app, or null when nothing is
  /// left of it.
  static String? name(String? raw) {
    if (raw == null) return null;
    final text = DownloadsText.clip(_clean(raw));
    return text.isEmpty ? null : text;
  }

  /// Any line of a notification or surface: [title]'s cleaning without the
  /// fallback word of a title, cut to [maxLineChars].
  static String line(String raw) {
    final text = _clean(raw);
    final runes = text.runes;
    final cut = runes.length <= maxLineChars
        ? text
        : '${String.fromCharCodes(runes.take(maxLineChars - 1)).trimRight()}…';
    return cut.isEmpty ? fallbackLine : cut;
  }

  /// [title] cut for a button's text: "Pause Dracula" stays short enough to
  /// read on the button.
  static String buttonTitle(String raw) {
    final text = title(raw);
    final runes = text.runes;
    if (runes.length <= maxButtonTitleChars) return text;
    return '${String.fromCharCodes(runes.take(maxButtonTitleChars - 1)).trimRight()}…';
  }
}
