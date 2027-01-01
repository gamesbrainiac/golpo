/// Joins the names of the chapters into one list (add-book-summaries design
/// D20): first by rules, without a model, then by the answer of a model, of
/// which Golpo refuses what the chapters speak against. Two entries are better
/// than a wrong join.
///
/// Pure: no storage, no request.
library;

import 'dart:math' show max;

import 'name_answers.dart';
import 'name_query.dart';
import 'summary_store.dart' show SummaryKind, SummaryPlace;

/// Where a model read of a person or place, and what it said. A chapter that
/// did not fit one request was read in parts, and who read one part saw as
/// little of the others as of another chapter.
final class NameMention {
  /// Creates it.
  const NameMention(this.textChapter, this.part, this.line);

  /// The text chapter.
  final int textChapter;

  /// The part of it, from 0.
  final int part;

  /// Who or what it is there.
  final String? line;

  /// Whether both were read at once.
  bool isReadWith(NameMention other) =>
      textChapter == other.textChapter && part == other.part;
}

/// A person or a place with all its names.
final class NameEntry {
  /// Creates it. [mentions] are in the order of the book.
  NameEntry({
    required this.kind,
    required this.names,
    required this.mentions,
    this.joinedLine,
  });

  /// What [found] says about one in a part of a chapter.
  NameEntry.found(FoundName found, int textChapter, int part)
    : this(
        kind: found.kind,
        names: found.names,
        mentions: [NameMention(textChapter, part, found.line)],
      );

  /// Person or place.
  final SummaryKind kind;

  /// The names, the one to show first.
  final List<String> names;

  /// Never empty.
  final List<NameMention> mentions;

  /// The line of the last request. It goes with the next mention, which knows
  /// more.
  final String? joinedLine;

  /// The names as they are compared.
  late final Set<String> keys = {for (final n in names) NameQuery(n).key};

  String get _first => NameQuery(names.first).key;

  /// The last word of each name.
  late final Set<String> _lastWords = {for (final k in keys) _lastWordOf(k)};

  /// The text chapters in which it was found, in order.
  late final List<int> textChapters = {for (final m in mentions) m.textChapter}
      .toList();

  /// For each of [textChapters] its latest line.
  late final Map<int, String> lines = {
    for (final m in mentions) m.textChapter: ?m.line,
  };

  /// What to show.
  String? get line => joinedLine ?? lines.values.lastOrNull;

  /// What the last request is told: the first line and the two latest.
  List<(int, String)> get toldLines {
    final all = [for (final e in lines.entries) (e.key, e.value)];
    return [...all.take(1), ...all.skip(max(1, all.length - 2))];
  }

  bool _isReadWith(NameEntry other) =>
      mentions.any((m) => other.mentions.any(m.isReadWith));

  bool _sharesName(NameEntry other) => keys.any(other.keys.contains);

  /// Whether a last word of a name of one occurs in the other.
  bool _hasToDoWith(NameEntry other) =>
      _speaksOf(other) || other._speaksOf(this);

  bool _speaksOf(NameEntry other) {
    final text = [...names, for (final (_, line) in toldLines) line];
    return other._lastWords
        .map(NameQuery.new)
        .any((word) => text.any(word.occursIn));
  }

  /// This and [other] as one, with the names of this first. Keeps no joined
  /// line.
  NameEntry merge(NameEntry other) {
    final known = {...keys};
    return NameEntry(
      kind: kind,
      names: [
        ...names,
        for (final n in other.names)
          if (known.add(NameQuery(n).key)) n,
      ],
      mentions: [...mentions, ...other.mentions],
    );
  }

  NameEntry _withLine(String? line) =>
      NameEntry(kind: kind, names: names, mentions: mentions, joinedLine: line);
}

String _lastWordOf(String key) => key.split(RegExp(r'[ \n]')).last;

int _capitalWordsOf(String name) =>
    name.trim().split(RegExp(r'\s+')).where((word) {
      final letter = RegExp(r'\p{L}', unicode: true).firstMatch(word)?[0];
      return letter != null && letter.toLowerCase() != letter;
    }).length;

/// What a model found in one chapter.
final class ChapterNames {
  /// Creates it.
  const ChapterNames({
    required this.reaches,
    required this.fingerprint,
    required this.model,
    required this.parts,
  });

  /// The chapter and how far it was heard.
  final SummaryPlace reaches;

  /// The fingerprint of the text and the instruction.
  final String fingerprint;

  /// The model that was asked.
  final String model;

  /// For each part of the chapter what was found in it.
  final List<List<FoundName>> parts;
}

/// The list over several chapters, as the last request left it.
final class JoinedNames {
  /// Creates it.
  const JoinedNames({
    required this.chapters,
    required this.entries,
    required this.model,
  });

  /// The chapters it is from: the place of each and the fingerprint of its
  /// [ChapterNames].
  final List<(SummaryPlace, String)> chapters;

  /// The people and places.
  final List<NameEntry> entries;

  /// The model that joined them.
  final String model;
}

/// [before] with the names of [chapters] added one by one, by rules alone.
/// What an entry was said to be in an earlier reading of one of them goes.
/// [order] has every text chapter, in the order of the book.
List<NameEntry> addChapters(
  List<NameEntry> before,
  List<ChapterNames> chapters,
  List<int> order,
) {
  if (chapters.isEmpty) return before;
  final anew = {for (final c in chapters) c.reaches.textChapter};
  final all = [
    for (final e in before)
      if (!e.textChapters.any(anew.contains))
        e
      else if ([
            for (final m in e.mentions)
              if (!anew.contains(m.textChapter)) m,
          ]
          case final kept when kept.isNotEmpty)
        NameEntry(
          kind: e.kind,
          names: e.names,
          mentions: kept,
          joinedLine: e.joinedLine,
        ),
  ];
  for (final chapter in chapters) {
    for (final (part, found) in chapter.parts.indexed) {
      for (final name in found) {
        _add(all, NameEntry.found(name, chapter.reaches.textChapter, part));
      }
    }
  }
  _joinShorter(all);
  return _inOrder(all, order);
}

/// Into the older entry that is surely the same one, or as a new one.
void _add(List<NameEntry> all, NameEntry entry) {
  var best = 0;
  var at = -1;
  for (final (i, old) in all.indexed) {
    if (old.kind != entry.kind || old._isReadWith(entry)) continue;
    final common = [
      for (final n in entry.names)
        if (old.keys.contains(NameQuery(n).key)) n,
    ];
    final strength = common.length >= 2
        ? 3
        : old._first == entry._first
        ? 2
        : common.any((n) => _capitalWordsOf(n) >= 2)
        ? 1
        : 0;
    if (strength > best) (best, at) = (strength, i);
  }
  if (at < 0) {
    all.add(entry);
  } else {
    all[at] = all[at].merge(entry);
  }
}

/// "Gregory" goes into "Lucian Gregory; Gregory", unless someone else could be
/// meant.
void _joinShorter(List<NameEntry> all) {
  for (var i = 0; i < all.length; i++) {
    final entry = all[i];
    final others = [
      for (final e in all)
        if (e != entry && e.kind == entry.kind) e,
    ];
    final hosts = [
      for (final e in others)
        if (e.keys.contains(entry._first)) e,
    ];
    if (hosts.length != 1) continue;
    final host = hosts.single;
    final last = _lastWordOf(entry._first);
    if (host._isReadWith(entry) ||
        others.any((e) => e != host && e._lastWords.contains(last))) {
      continue;
    }
    all[all.indexOf(host)] = host.merge(entry);
    all.removeAt(i);
    // One less can settle what was open before.
    i = -1;
  }
}

List<NameEntry> _inOrder(List<NameEntry> all, List<int> order) {
  final rank = {for (final (i, c) in order.indexed) c: i};
  int compare(NameMention a, NameMention b) {
    final byChapter = rank[a.textChapter]!.compareTo(rank[b.textChapter]!);
    return byChapter != 0 ? byChapter : a.part.compareTo(b.part);
  }

  final sorted = [
    for (final (i, e) in all.indexed)
      (
        i,
        NameEntry(
          kind: e.kind,
          names: e.names,
          mentions: [...e.mentions]..sort(compare),
          joinedLine: e.joinedLine,
        ),
      ),
  ];
  sorted.sort((a, b) {
    final c = compare(a.$2.mentions.first, b.$2.mentions.first);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final (_, e) in sorted) e];
}

/// What the last request is asked about: each of [entries] with its number,
/// from 1. [order] has every text chapter, in the order of the book.
String listFor(List<NameEntry> entries, List<int> order) => [
  for (final (i, e) in entries.indexed)
    [
      '${i + 1}',
      if (e.kind == SummaryKind.place) 'PLACE' else 'PERSON',
      e.names.join('; '),
      if (e.toldLines case final told when told.isNotEmpty)
        [
          for (final (chapter, line) in told)
            'Chapter ${order.indexOf(chapter) + 1}: $line'
                '${RegExp(r'[.!?…。！？]$').hasMatch(line) ? '' : '.'}',
        ].join(' '),
    ].join(' | '),
].join('\n');

/// [entries] with the one that can best be left out of the last request moved
/// away: places first, then those with the fewest chapters, the oldest first.
/// [order] has every text chapter, in the order of the book.
List<NameEntry> withoutLeast(List<NameEntry> entries, List<int> order) {
  List<int> weight(NameEntry e) => [
    if (e.kind == SummaryKind.place) 0 else 1,
    e.textChapters.length,
    order.indexOf(e.textChapters.last),
  ];
  var least = 0;
  for (var i = 1; i < entries.length; i++) {
    final (a, b) = (weight(entries[i]), weight(entries[least]));
    final differs = [0, 1, 2].where((k) => a[k] != b[k]).firstOrNull;
    if (differs != null && a[differs] < b[differs]) least = i;
  }
  return [...entries]..removeAt(least);
}

final _answerLine = RegExp(
  r'^[^\p{L}\p{N}]*(\d+(?:[\s,;&+]+\d+)*)[\s*.]*\|(.*)$',
  unicode: true,
);

/// [all] after the [answer] about [asked], which are some of them and numbered
/// by [listFor]; null when the answer cannot be read. What it joins wrongly, or
/// does not name, stays as it was.
List<NameEntry>? joinByAnswer(
  String answer,
  List<NameEntry> asked,
  List<NameEntry> all,
  List<int> order,
) {
  final used = <int>{};

  /// By the first of the entries it was made from.
  final joined = <NameEntry, NameEntry>{};
  var isReadable = false;
  for (final text in answer.split(RegExp(r'[\r\n]+'))) {
    final match = _answerLine.firstMatch(text);
    if (match == null) continue;
    isReadable = true;
    final numbers = {
      for (final n in RegExp(r'\d+').allMatches(match[1]!))
        int.tryParse(n[0]!) ?? 0,
    };
    if (numbers.any((n) => n < 1 || n > asked.length || used.contains(n))) {
      continue;
    }
    final group = [for (final n in numbers.toList()..sort()) asked[n - 1]];
    if (!_mayBeOne(group)) continue;
    used.addAll(numbers);
    final line = _withoutNames(match[2]!, group);
    if (group.length == 1) {
      joined[group.single] = group.single._withLine(
        line ?? group.single.joinedLine,
      );
      continue;
    }
    // The fullest name is shown.
    var main = group.first;
    for (final e in group) {
      if (_capitalWordsOf(e.names.first) > _capitalWordsOf(main.names.first)) {
        main = e;
      }
    }
    joined[group.first] = group
        .where((e) => e != main)
        .fold(main, (a, b) => a.merge(b))
        ._withLine(line);
  }
  if (!isReadable) return null;
  final gone = {for (final n in used) asked[n - 1]};
  return _inOrder([
    for (final e in all) ?joined[e] ?? (gone.contains(e) ? null : e),
  ], order);
}

/// Whether nothing speaks against all of [group] being one.
bool _mayBeOne(List<NameEntry> group) {
  if (group.length == 1) return true;
  for (final a in group) {
    final others = group.where((b) => b != a);
    for (final b in others) {
      if (a.kind != b.kind) return false;
      // Who read that text saw two.
      if (a._isReadWith(b) && !a._sharesName(b)) return false;
    }
    if (!others.any(a._hasToDoWith)) return false;
  }
  return true;
}

final _kindWord = RegExp(r'^[\s*]*(PERSON|PLACE)[\s*]*$', caseSensitive: false);

/// What [text] says after the names of [group] that it repeats in front.
String? _withoutNames(String text, List<NameEntry> group) {
  final keys = {for (final e in group) ...e.keys};
  bool isName(String part) =>
      part.split(';').every((n) => keys.contains(NameQuery(n).key));
  final parts = text.split('|').where((p) => p.trim().isNotEmpty).toList();
  while (parts.length > 1 &&
      (_kindWord.hasMatch(parts.first) || isName(parts.first))) {
    parts.removeAt(0);
  }
  if (parts.isEmpty) return null;
  var line = trimLine(parts.first);
  final names = [for (final e in group) ...e.names]
    ..sort((a, b) => b.length.compareTo(a.length));
  for (var again = true; again && line != null;) {
    again = false;
    for (final name in names) {
      final rest = RegExp(
        '^[*_"“]*${RegExp.escape(name)}[*_"”]*(?:\\s*[:;,]|\\s+[-–—])\\s+(.+)\$',
        caseSensitive: false,
        unicode: true,
      ).firstMatch(line!);
      if (rest == null) continue;
      line = trimLine(rest[1]!);
      again = true;
      break;
    }
  }
  return line != null && isName(line) ? null : line;
}
