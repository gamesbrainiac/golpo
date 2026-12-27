import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show PluginReportLimits;

// The address behind "Report a problem with this plugin" (open-store-plugins
// design D15). The function takes the plugin's name and version and nothing
// else, so no id, setting, key, account, book or device detail can reach the
// address. Both are text written by a stranger: see [_plain].

/// Golpo's public "new issue" page, without anything filled in.
const pluginReportPage = 'https://github.com/gamesbrainiac/golpo/issues/new';

/// What stands in the report for a name or version with nothing to show.
const pluginReportUnknown = 'unknown';

/// The new-issue page with a title and a text that name the plugin.
///
/// The name and version stand between backticks, where GitHub shows text as it
/// is: no Markdown, no HTML, and an `@name` notifies nobody.
Uri pluginReportAddress({required String name, required String? version}) {
  final shownName = _plain(
    name,
    maxCharacters: PluginReportLimits.maxNameCharacters,
    maxEncoded: PluginReportLimits.maxNameEncodedChars,
  );
  final shownVersion = _plain(
    version ?? '',
    maxCharacters: PluginReportLimits.maxVersionCharacters,
    maxEncoded: PluginReportLimits.maxVersionEncodedChars,
  );
  final title = 'Problem with plugin: `$shownName` `$shownVersion`';
  final body =
      'Plugin: `$shownName`\n'
      'Version: `$shownVersion`\n'
      '\n'
      'What went wrong?\n'
      '\n'
      'Please leave out passwords, keys and other private details.';
  // `encodeComponent` writes a space as %20 and escapes & = # % and +, so the
  // text cannot end its parameter or start another.
  return Uri.parse(
    '$pluginReportPage'
    '?title=${Uri.encodeComponent(title)}'
    '&body=${Uri.encodeComponent(body)}',
  );
}

final RegExp _space = RegExp(r'[\s\u0085]+', unicode: true);

/// Everything that is not drawn or changes how the text around it is drawn:
/// controls, direction marks, zero-width and other ignorable characters,
/// private-use ones, half surrogates and the blank Braille cell; and the
/// backtick, which would end the quotation. The two joiners and the two emoji
/// variation selectors are left to the next two patterns: emoji need them, and
/// so do Bengali and Persian words.
final RegExp _removed = RegExp(
  r'(?![\u200C\u200D\uFE0E\uFE0F])'
  r'[`\u2800\p{Cc}\p{Cf}\p{Co}\p{Cs}\p{Default_Ignorable_Code_Point}]',
  unicode: true,
);

/// Variation selectors with no character before them to act on.
final RegExp _straySelector = RegExp(
  r'(?<=^|[\s\u200C\u200D\uFE0E\uFE0F])[\uFE0E\uFE0F]+',
  unicode: true,
);

/// Joiners with no character before them, so that no run of them hides data.
final RegExp _strayJoiner = RegExp(
  r'(?<=^|[\s\u200C\u200D])[\u200C\u200D]+',
  unicode: true,
);

/// [text] as one line of visible characters without backticks, cut to the
/// limits; [pluginReportUnknown] when nothing is left (an empty quotation
/// would let the backticks pair up differently).
String _plain(
  String text, {
  required int maxCharacters,
  required int maxEncoded,
}) {
  final plain = text
      .replaceAll(_space, ' ')
      .replaceAll(_removed, '')
      .replaceAll(_straySelector, '')
      .replaceAll(_strayJoiner, '')
      .replaceAll(_space, ' ')
      .trim();
  if (plain.isEmpty) return pluginReportUnknown;
  return _cut(plain, maxCharacters, maxEncoded);
}

const _ellipsis = '\u2026';

int _encodedLength(String text) => Uri.encodeComponent(text).length;

/// The longest start of [text] within both limits, whole visible characters
/// only, with an ellipsis (counted) when something was cut.
String _cut(String text, int maxCharacters, int maxEncoded) {
  final characters = text.characters;
  if (characters.length <= maxCharacters &&
      _encodedLength(text) <= maxEncoded) {
    return text;
  }
  final kept = StringBuffer();
  var encoded = _encodedLength(_ellipsis);
  for (final c in characters.take(maxCharacters - 1)) {
    encoded += _encodedLength(c);
    if (encoded > maxEncoded) break;
    kept.write(c);
  }
  return '${kept.toString().trimRight()}$_ellipsis';
}
