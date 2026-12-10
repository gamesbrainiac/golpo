/// Typed arguments of the gateway's entry points and their checks (task 4.4;
/// plugin-host-api spec, "Search contract", "Metadata contract",
/// "Progress-sync contract"). Whatever the app passes is validated and
/// bounded here, then encoded as plain JSON, before a plugin sees it.
library;

import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';

/// `search`'s first argument: `{ text, author?, narrator? }`.
final class PluginSearchQuery {
  const PluginSearchQuery({required this.text, this.author, this.narrator});

  final String text;
  final String? author;
  final String? narrator;
}

/// `searchTexts`'s first argument: `{ text, author?, language? }`.
final class PluginTextQuery {
  const PluginTextQuery({required this.text, this.author, this.language});

  final String text;
  final String? author;

  /// A BCP 47 tag such as `en` or `pt-BR`; the plugin sees it canonicalised.
  final String? language;
}

/// `lookupMetadata`'s argument: `{ title, authors, isbn?, asin? }`.
final class PluginMetadataQuery {
  const PluginMetadataQuery({
    required this.title,
    this.authors = const [],
    this.isbn,
    this.asin,
  });

  final String title;
  final List<String> authors;

  /// ISBN-10 or ISBN-13, digits with an optional `X` check digit and
  /// optional hyphens or spaces.
  final String? isbn;

  /// An Amazon-style 10 character identifier.
  final String? asin;
}

/// An argument failure: [argument] names the offending argument.
final class ArgumentProblem {
  const ArgumentProblem(this.argument);

  final String argument;
}

bool _cleanText(String s, int maxChars) {
  if (s.runes.length > maxChars) return false;
  // Unchanged by sanitising: no control, format or bidi characters, no line
  // breaks, nothing to trim; and not empty.
  return sanitizeDisplayText(s) == s;
}

/// Null when [id] is acceptable as a book id.
ArgumentProblem? checkBookId(String id, [String name = 'id']) =>
    isValidOpaqueId(id) ? null : ArgumentProblem(name);

/// Null when [token] is null (first page) or an acceptable page token.
ArgumentProblem? checkPageToken(String? token) {
  if (token == null) return null;
  if (token.isEmpty ||
      token.runes.length > ContractLimits.pageTokenMaxLength ||
      !isValidOpaqueId(token, maxLength: ContractLimits.pageTokenMaxLength)) {
    return const ArgumentProblem('page');
  }
  return null;
}

ArgumentProblem? checkSearchQuery(PluginSearchQuery q) {
  if (!_cleanText(q.text, maxGatewayQueryChars)) {
    return const ArgumentProblem('query.text');
  }
  final author = q.author;
  if (author != null && !_cleanText(author, maxGatewayQueryChars)) {
    return const ArgumentProblem('query.author');
  }
  final narrator = q.narrator;
  if (narrator != null && !_cleanText(narrator, maxGatewayQueryChars)) {
    return const ArgumentProblem('query.narrator');
  }
  return null;
}

Map<String, Object?> encodeSearchQuery(PluginSearchQuery q) => {
  'text': q.text,
  'author': ?q.author,
  'narrator': ?q.narrator,
};

ArgumentProblem? checkTextQuery(PluginTextQuery q) {
  if (!_cleanText(q.text, maxGatewayQueryChars)) {
    return const ArgumentProblem('query.text');
  }
  final author = q.author;
  if (author != null && !_cleanText(author, maxGatewayQueryChars)) {
    return const ArgumentProblem('query.author');
  }
  final language = q.language;
  if (language != null && canonicalLanguageTag(language) == null) {
    return const ArgumentProblem('query.language');
  }
  return null;
}

Map<String, Object?> encodeTextQuery(PluginTextQuery q) => {
  'text': q.text,
  'author': ?q.author,
  'language': ?(q.language == null ? null : canonicalLanguageTag(q.language!)),
};

final _isbn = RegExp(r'^(?:\d{9}[\dXx]|\d{13})$');
final _asin = RegExp(r'^[A-Za-z0-9]{10}$');

ArgumentProblem? checkMetadataQuery(PluginMetadataQuery q) {
  if (!_cleanText(q.title, maxGatewayMetadataTitleChars)) {
    return const ArgumentProblem('query.title');
  }
  if (q.authors.length > ContractLimits.maxPeople) {
    return const ArgumentProblem('query.authors');
  }
  for (final a in q.authors) {
    if (!_cleanText(a, maxGatewayMetadataPersonChars)) {
      return const ArgumentProblem('query.authors');
    }
  }
  final isbn = q.isbn;
  if (isbn != null && !_isbn.hasMatch(isbn.replaceAll(RegExp('[- ]'), ''))) {
    return const ArgumentProblem('query.isbn');
  }
  final asin = q.asin;
  if (asin != null && !_asin.hasMatch(asin)) {
    return const ArgumentProblem('query.asin');
  }
  return null;
}

Map<String, Object?> encodeMetadataQuery(PluginMetadataQuery q) => {
  'title': q.title,
  'authors': List<String>.of(q.authors),
  'isbn': ?q.isbn?.replaceAll(RegExp('[- ]'), ''),
  'asin': ?q.asin,
};

/// Checks the entries the host pushes: 1..`maxProgressEntries`, distinct
/// valid book ids, finite non-negative positions within a plausible length.
ArgumentProblem? checkPushEntries(List<PluginProgressEntry> entries) {
  if (entries.length > ContractLimits.maxProgressEntries) {
    return const ArgumentProblem('entries');
  }
  final seen = <String>{};
  for (final e in entries) {
    if (!isValidOpaqueId(e.bookId) || !seen.add(e.bookId)) {
      return const ArgumentProblem('entries.bookId');
    }
    final p = e.positionSeconds;
    if (!p.isFinite || p < 0 || p > ContractLimits.maxDurationSeconds) {
      return const ArgumentProblem('entries.positionSeconds');
    }
    if (e.updatedAt.year < ContractLimits.minYear ||
        e.updatedAt.year > ContractLimits.maxYear) {
      return const ArgumentProblem('entries.updatedAt');
    }
  }
  return null;
}

/// UTC RFC 3339 text of [t].
String encodeTimestamp(DateTime t) => t.toUtc().toIso8601String();

List<Map<String, Object?>> encodePushEntries(
  List<PluginProgressEntry> entries,
) => [
  for (final e in entries)
    {
      'bookId': e.bookId,
      'positionSeconds': e.positionSeconds,
      'finished': e.finished,
      'updatedAt': encodeTimestamp(e.updatedAt),
    },
];
