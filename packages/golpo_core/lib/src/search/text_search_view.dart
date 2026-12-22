/// What the text sections of a search show: the format filter, the format a
/// result is fetched in, and the "Already on this device" group (tasks 1.16
/// of add-companion-texts; design D11). The Link a text screen and the Search
/// tab both read a [SearchState] through [TextSearchView.of].
library;

import '../companion/link/link_types.dart';
import '../plugins/contracts/contracts.dart';
import 'search_result_vm.dart';
import 'search_source.dart';
import 'search_state.dart';
import 'source_state.dart';

/// The format filter of the Link a text screen (All, EPUB, MOBI, TXT).
enum TextFormatFilter {
  all(null),
  epub(TextFormat.epub),
  mobi(TextFormat.mobi),
  txt(TextFormat.txt);

  const TextFormatFilter(this.format);

  /// The one format kept, or null for All.
  final TextFormat? format;

  /// Whether [row] is kept: it offers the filter's format (All keeps every
  /// text).
  bool keeps(SearchResultVm row) =>
      format == null || row.formatOffers.any((o) => o.format == format);
}

/// The order a text's format is chosen in when the user picked none: EPUB
/// (has real chapters), then MOBI, then TXT. The design names no order; this
/// is a judgement call.
const List<TextFormat> textFormatPreference = [
  TextFormat.epub,
  TextFormat.mobi,
  TextFormat.txt,
];

/// The offer a text is fetched in: the one for [wanted] when given and
/// offered, else the most preferred offered format; null for no offers.
TextFormatOffer? chooseTextOffer(
  Iterable<TextFormatOffer> offers, {
  TextFormat? wanted,
}) {
  TextFormatOffer? best;
  var bestRank = textFormatPreference.length;
  for (final offer in offers) {
    if (offer.format == wanted) return offer;
    final rank = textFormatPreference.indexOf(offer.format);
    if (rank < bestRank) {
      best = offer;
      bestRank = rank;
    }
  }
  return wanted == null ? best : null;
}

/// The Link a text query: the audiobook's title and author, as
/// "Dracula Bram Stoker". A blank author leaves the title alone.
String linkTextQuery(String title, String? author) {
  final parts = [
    title.trim(),
    if (author != null && author.trim().isNotEmpty) author.trim(),
  ];
  return parts.join(' ');
}

/// A text already stored on the device, as the dedupe knows it.
final class TextOnDevice {
  const TextOnDevice({required this.textId, required this.bookId});

  /// The stored text's id.
  final String textId;

  /// The audiobook it is linked to, null for an unlinked text (which one tap
  /// links without fetching again).
  final String? bookId;

  bool get isLinked => bookId != null;
}

/// The plugin texts on the device by (plugin id, item id, format). File-linked
/// texts have no plugin item and never match (the design gives no way to
/// recognise them).
final class TextOnDeviceIndex {
  TextOnDeviceIndex._(this._byKey);

  /// An index that knows no text.
  TextOnDeviceIndex.empty() : _byKey = const {};

  /// The index of [texts] (linked and unlinked).
  factory TextOnDeviceIndex.of(Iterable<CompanionTextLink> texts) {
    final byKey = <String, TextOnDevice>{};
    for (final t in texts) {
      final plugin = t.pluginId;
      final item = t.pluginItemId;
      if (t.sourceKind != TextSourceKind.plugin ||
          plugin == null ||
          item == null) {
        continue;
      }
      final key = _key(plugin, item, t.format);
      final known = byKey[key];
      // An unlinked copy wins: it can be linked without a download.
      if (known == null || (known.isLinked && t.bookId == null)) {
        byKey[key] = TextOnDevice(textId: t.id, bookId: t.bookId);
      }
    }
    return TextOnDeviceIndex._(byKey);
  }

  final Map<String, TextOnDevice> _byKey;

  /// The stored copy of the item, or null.
  TextOnDevice? find(String pluginId, String itemId, TextFormat format) =>
      _byKey[_key(pluginId, itemId, format)];

  static String _key(String pluginId, String itemId, TextFormat format) =>
      '${pluginId.length}:$pluginId|${itemId.length}:$itemId|${format.wireName}';
}

/// One text result as the screen shows it.
final class TextResultRow {
  const TextResultRow({
    required this.result,
    required this.offer,
    this.onDevice,
  });

  final SearchResultVm result;

  /// The format a tap fetches or links, with its size when known.
  final TextFormatOffer offer;

  /// The stored copy of this item in [offer]'s format, or null. A row with
  /// one is never fetched again.
  final TextOnDevice? onDevice;
}

/// One plugin's text section after the filter and the dedupe.
final class TextSectionView {
  const TextSectionView({
    required this.source,
    required this.state,
    required this.rows,
  });

  final SearchSource source;

  /// The section's own state (searching, offline, sign-in, rate limited,
  /// failed, empty or results), unchanged.
  final SourceState state;

  /// The rows left to show: after the format filter, without the texts
  /// already on the device.
  final List<TextResultRow> rows;

  /// Whether the section has results but the filter or the dedupe left none.
  bool get allFilteredOut =>
      state.status == SourceStatus.results && rows.isEmpty;
}

/// The text sections of a [SearchState], filtered and deduplicated.
final class TextSearchView {
  TextSearchView._(this.sections, this.alreadyOnDevice);

  /// One section per texts plugin, in the state's order (the user's plugin
  /// order). One plugin's failure never touches another's rows.
  final List<TextSectionView> sections;

  /// Results whose stored copy is on the device, from every section.
  final List<TextResultRow> alreadyOnDevice;

  /// Reads the text sections of [state].
  factory TextSearchView.of(
    SearchState state, {
    TextFormatFilter filter = TextFormatFilter.all,
    TextOnDeviceIndex? device,
  }) {
    final index = device ?? TextOnDeviceIndex.empty();
    final sections = <TextSectionView>[];
    final already = <TextResultRow>[];
    for (final section in state.sections) {
      if (section.source.kind != SearchSourceKind.text) continue;
      final rows = <TextResultRow>[];
      for (final result in section.state.results) {
        if (!filter.keeps(result)) continue;
        final offer = chooseTextOffer(
          result.formatOffers,
          wanted: filter.format,
        );
        if (offer == null) continue;
        final stored = index.find(
          section.source.pluginId,
          result.itemId,
          offer.format,
        );
        final row = TextResultRow(
          result: result,
          offer: offer,
          onDevice: stored,
        );
        (stored == null ? rows : already).add(row);
      }
      sections.add(
        TextSectionView(
          source: section.source,
          state: section.state,
          rows: List.unmodifiable(rows),
        ),
      );
    }
    return TextSearchView._(
      List.unmodifiable(sections),
      List.unmodifiable(already),
    );
  }
}
