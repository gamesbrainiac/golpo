/// The availability badge of a result row.
library;

import '../plugins/contracts/contracts.dart';
import 'search_strings.dart';

/// What a badge says.
enum SearchBadgeKind { play, inLibrary, owned, free, credits, freeText }

/// A text badge: it always has a [label] and a [spokenLabel], so meaning is
/// never carried by colour or icon alone. A price has no badge at all.
final class SearchBadge {
  const SearchBadge._(this.kind, [this.credits]);

  /// A book in the library.
  static const play = SearchBadge._(SearchBadgeKind.play);

  /// A plugin result that is exactly a library book.
  static const inLibrary = SearchBadge._(SearchBadgeKind.inLibrary);

  /// An `owned` availability.
  static const owned = SearchBadge._(SearchBadgeKind.owned);

  /// A `free` availability. It is never shown or read: a free audiobook has no
  /// tag. It only lets the cost check compare what a search result said.
  static const free = SearchBadge._(SearchBadgeKind.free);

  /// A text result.
  static const freeText = SearchBadge._(SearchBadgeKind.freeText);

  /// A cost of [count] credits; a non-positive [count] has no badge.
  static SearchBadge? credit(int count) =>
      count >= 1 ? SearchBadge._(SearchBadgeKind.credits, count) : null;

  final SearchBadgeKind kind;

  /// The credit count, only for [SearchBadgeKind.credits].
  final int? credits;

  /// The badge text.
  String get label => switch (kind) {
    SearchBadgeKind.play => SearchStrings.play,
    SearchBadgeKind.inLibrary => SearchStrings.libraryName,
    SearchBadgeKind.owned => SearchStrings.owned,
    SearchBadgeKind.free => '',
    SearchBadgeKind.credits => SearchStrings.credits(credits!),
    SearchBadgeKind.freeText => SearchStrings.freeText,
  };

  /// What a screen reader says for the badge.
  String get spokenLabel => switch (kind) {
    SearchBadgeKind.freeText => SearchStrings.freeTextSpoken,
    SearchBadgeKind.inLibrary => SearchStrings.inLibrarySpoken,
    _ => label,
  };

  @override
  bool operator ==(Object other) =>
      other is SearchBadge && other.kind == kind && other.credits == credits;

  @override
  int get hashCode => Object.hash(kind, credits);

  @override
  String toString() => 'SearchBadge($label)';
}

/// The badge of a plugin availability. A free audiobook and an availability
/// the host does not know (for example a price) have no badge.
SearchBadge? badgeForAvailability(PluginAvailability? availability) =>
    switch (availability) {
      OwnedAvailability() => SearchBadge.owned,
      FreeAvailability() => null,
      CreditAvailability(:final credits) => SearchBadge.credit(credits),
      null => null,
    };
