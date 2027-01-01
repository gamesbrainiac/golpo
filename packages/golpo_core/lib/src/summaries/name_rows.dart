/// The form in which names are stored (add-book-summaries design D20): JSON in
/// the `body` of `chapter_names` and `joined_names`. A body this build cannot
/// read counts as not there, and the names are found again.
library;

import 'dart:convert';

import 'name_answers.dart';
import 'name_instructions.dart';
import 'name_list.dart';
import 'summary_store.dart';

/// The body for [ChapterNames.parts].
String encodeParts(List<List<FoundName>> parts) => jsonEncode([
  for (final part in parts)
    [
      for (final n in part)
        {'kind': n.kind.name, 'names': n.names, 'line': ?n.line},
    ],
]);

/// The parts in [body], or null.
List<List<FoundName>>? decodeParts(String body) => _read(
  () => [
    for (final part in jsonDecode(body) as List)
      [
        for (final n in part as List)
          (
            kind: _kind((n as Map)['kind']),
            names: _names(n['names']),
            line: n['line'] as String?,
          ),
      ],
  ],
);

/// The body for [joined].
String encodeJoined(JoinedNames joined) => jsonEncode({
  'chapters': [
    for (final (place, fingerprint) in joined.chapters)
      [place.audioChapter, place.textChapter, place.blockEnd, fingerprint],
  ],
  'entries': [
    for (final e in joined.entries)
      {
        'kind': e.kind.name,
        'names': e.names,
        'line': ?e.joinedLine,
        'mentions': [
          for (final m in e.mentions) [m.textChapter, m.part, m.line],
        ],
      },
  ],
});

/// The fingerprint of a list over [chapters], with the words of the
/// instruction.
String joinedFingerprint(List<(SummaryPlace, String)> chapters) =>
    SummaryBasis.fingerprintOf([
      NameInstructions.join,
      for (final (_, fingerprint) in chapters) fingerprint,
    ]);

/// The list in [body] that [model] joined, or null when it cannot be read or
/// was joined by another instruction.
JoinedNames? decodeJoined(String body, String fingerprint, String model) =>
    _read(() {
      final map = jsonDecode(body) as Map;
      final chapters = [
        for (final c in map['chapters'] as List)
          (
            SummaryPlace(
              audioChapter: (c as List)[0] as int,
              textChapter: c[1] as int,
              blockEnd: c[2] as int,
            ),
            c[3] as String,
          ),
      ];
      if (joinedFingerprint(chapters) != fingerprint) return null;
      final known = {for (final (place, _) in chapters) place.textChapter};
      return JoinedNames(
        chapters: chapters,
        model: model,
        entries: [
          for (final e in map['entries'] as List)
            NameEntry(
              kind: _kind((e as Map)['kind']),
              names: _names(e['names']),
              joinedLine: e['line'] as String?,
              mentions: _some([
                for (final m in e['mentions'] as List)
                  if (known.contains((m as List)[0]))
                    NameMention(m[0] as int, m[1] as int, m[2] as String?)
                  else
                    throw const FormatException(),
              ]),
            ),
        ],
      );
    });

SummaryKind _kind(Object? name) => switch (name) {
  'character' => SummaryKind.character,
  'place' => SummaryKind.place,
  _ => throw const FormatException(),
};

List<String> _names(Object? list) =>
    _some([for (final n in list! as List) n as String]);

List<T> _some<T>(List<T> list) =>
    list.isEmpty ? throw const FormatException() : list;

T? _read<T>(T? Function() read) {
  try {
    return read();
  } on Object {
    // Not told: the text of the error quotes the body.
    return null;
  }
}
