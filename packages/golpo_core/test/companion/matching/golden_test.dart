/// Golden chapter lists through [alignChapters] (add-companion-texts task
/// 3.5): the real-world fixtures in `test/fixtures/chapter_matching/real-world`
/// and the scenario fixtures next to them, determinism, the offline
/// structure of the matching library and its time budgets.
@Timeout(Duration(seconds: 120))
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../support/chapter_matching_fixtures.dart';
import '../../support/epub_convert_support.dart';

/// True under `make check` (tools/check.sh exports `GOLPO_GATE`): the machine
/// runs many gates at once, so time budgets are loosened. Run alone, the
/// strict budgets of the spec apply.
final bool _underGate = Platform.environment['GOLPO_GATE'] == '1';

/// Strict budget (spec: 500 by 500 in one second) and the loose one used
/// under the gate.
const _strictBudget = Duration(seconds: 1);
const _looseBudget = Duration(seconds: 8);
Duration get _budget => budget(_underGate ? _looseBudget : _strictBudget);

/// The one import of `dart:math` the matching library may have: these three
/// functions are pure, `Random` stays out (the length check, task 3.31).
const _pureMath = "import 'dart:math' show log, max, min;";

/// What the aligner does differently from the human-correct mapping, per
/// fixture. A fixture listed here asserts exactly these differences (so the
/// test fails, and the entry must go, once the aligner is fixed). Empty when
/// the aligner agrees everywhere. See the report of TXT-305.
const Map<String, List<String>> _knownDisagreements = {};

/// The same for the Beacon Second Reader golden (task 2.31). Its first story
/// is matched rightly but flagged: design D8 step 5 marks a match uncertain
/// when both neighbours sit at another offset, and the story parts between
/// the matches ("—II") move the offset at every story in parts.
const List<String> _beaconKnownDisagreements = [
  'audio 1: uncertain, expected confident',
  'summary "35 of 68 audio chapters matched, 1 to check", expected '
      '"35 of 68 audio chapters matched"',
];

List<String> _titles(Object? list) => [
  for (final e in (list! as List).cast<Map<String, Object?>>())
    e['title']! as String,
];

/// The differences between [result] and the fixture's expected block.
List<String> _differences(
  Map<String, Object?> fixture,
  ChapterAlignment result,
) {
  final diffs = <String>[];
  final audio = (fixture['audio']! as List).cast<Map<String, Object?>>();
  final text = (fixture['text']! as List).cast<Map<String, Object?>>();
  final expected = fixture['expected']! as Map<String, Object?>;
  final audioPos = {
    for (var i = 0; i < audio.length; i++) audio[i]['index']! as int: i,
  };
  final textPos = {
    for (var j = 0; j < text.length; j++) text[j]['index']! as int: j,
  };
  for (final p in (expected['pairs']! as List).cast<Map<String, Object?>>()) {
    final a = audioPos[p['audio']]!;
    final want = p['text'] == null ? null : textPos[p['text']]!;
    final pair = result.pairFor(a);
    final got = pair?.text;
    if (got != want) diffs.add('audio $a: text $got, expected $want');
    final conf = pair == null
        ? null
        : (pair.uncertain ? 'uncertain' : 'confident');
    if (got == want && conf != p['confidence']) {
      diffs.add('audio $a: $conf, expected ${p['confidence']}');
    }
  }
  if (expected['unmatchedText'] is List) {
    final want = [
      for (final i in (expected['unmatchedText']! as List)) textPos[i as int]!,
    ];
    if (result.unmatchedText.toString() != want.toString()) {
      diffs.add('unmatched text ${result.unmatchedText}, expected $want');
    }
  }
  final summary = (expected['summary']! as Map).cast<String, Object?>();
  if (result.summary.text != summary['text']) {
    diffs.add(
      'summary "${result.summary.text}", expected "${summary['text']}"',
    );
  }
  if (result.summary.orderOnly != summary['orderOnly']) {
    diffs.add('orderOnly ${result.summary.orderOnly}');
  }
  return diffs;
}

bool _isPairFixture(Map<String, Object?> f) {
  final e = f['expected'];
  return f['audio'] is List &&
      f['text'] is List &&
      e is Map &&
      e['pairs'] is List &&
      e['summary'] is Map;
}

/// Runs [action] [runs] times after one warm-up and returns the median.
Duration _median(void Function() action, {int runs = 5}) {
  action();
  final times = <int>[];
  for (var i = 0; i < runs; i++) {
    final w = Stopwatch()..start();
    action();
    w.stop();
    times.add(w.elapsedMicroseconds);
  }
  times.sort();
  return Duration(microseconds: times[runs ~/ 2]);
}

List<String> _numbered(int n) => [for (var i = 1; i <= n; i++) 'Chapter $i'];

String _roman(int n) {
  const table = [
    (1000, 'M'), (900, 'CM'), (500, 'D'), (400, 'CD'), (100, 'C'), //
    (90, 'XC'), (50, 'L'), (40, 'XL'), (10, 'X'), (9, 'IX'), (5, 'V'),
    (4, 'IV'), (1, 'I'),
  ];
  final b = StringBuffer();
  var rest = n;
  for (final (v, s) in table) {
    while (rest >= v) {
      b.write(s);
      rest -= v;
    }
  }
  return b.toString();
}

void main() {
  group('real-world golden chapter lists', () {
    final names = realWorldChapterMatchingFixtureNames();

    test('there are fixtures for every category of the task', () {
      expect(
        names,
        containsAll([
          'pride-and-prejudice',
          'alices-adventures-in-wonderland',
          'treasure-island',
          'a-tale-of-two-cities',
          'adventures-of-sherlock-holmes',
          'frankenstein',
          'a-christmas-carol',
          'grouped-sections',
        ]),
      );
    });

    for (final name in names) {
      final fixture = loadRealWorldChapterMatchingFixture(name);
      test('$name carries a source note and a limitation flag', () {
        expect(fixture['source'], contains('memory'));
        expect(fixture['knownLimitation'], isA<bool>());
        expect(_isPairFixture(fixture), isTrue);
      });
      test('$name matches the human-correct mapping', () {
        final result = alignChapters(
          _titles(fixture['audio']),
          _titles(fixture['text']),
        );
        final diffs = _differences(fixture, result);
        final known = _knownDisagreements[name];
        if (known == null) {
          expect(diffs, isEmpty);
        } else {
          // Recorded finding: exactly these differences, no others.
          expect(diffs, known);
        }
      });
    }

    test('the scenario fixtures match too', () {
      for (final name in chapterMatchingFixtureNames()) {
        final fixture = loadChapterMatchingFixture(name);
        if (!_isPairFixture(fixture)) continue;
        final audio = (fixture['audio']! as List).cast<Map<String, Object?>>();
        final result = alignChapters(
          _titles(audio),
          _titles(fixture['text']),
          singleFileWithoutChapters:
              audio.length == 1 && audio.first['source'] == 'single-file',
        );
        expect(_differences(fixture, result), isEmpty, reason: name);
      }
    });
  });

  group('real book: The Beacon Second Reader (task 2.31)', () {
    final dir = Directory(
      '${realWorldChapterMatchingFixtureDir().path}/beacon-second-reader',
    );
    final golden = jsonDecode(
      File('${dir.path}/golden.json').readAsStringSync(),
    ) as Map<String, Object?>;
    late final List<String> detected;

    setUpAll(() async {
      final epub = await convertEpubBytes(
        File('${dir.path}/book.epub').readAsBytesSync(),
      );
      detected = [for (final c in convertedChapters(epub)) c.title];
    });

    test('the converter finds the chapters of the contents list', () {
      expect(detected.length, greaterThanOrEqualTo(60));
      expect(detected, _titles(golden['text']));
    });

    test('the 68 audio chapters match the human-correct mapping', () {
      final audio = _titles(golden['audio']);
      expect(audio, hasLength(68));
      final result = alignChapters(audio, detected);
      expect(_differences(golden, result), _beaconKnownDisagreements);
    });
  });

  group('determinism', () {
    final fixtures = [
      for (final n in realWorldChapterMatchingFixtureNames())
        (n, loadRealWorldChapterMatchingFixture(n)),
    ];

    test('the same input 50 times gives equal results', () {
      for (final (name, f) in fixtures) {
        final audio = _titles(f['audio']);
        final text = _titles(f['text']);
        final first = alignChapters(audio, text);
        for (var i = 0; i < 50; i++) {
          final again = alignChapters(audio, text);
          expect(again, first, reason: name);
          expect(again.hashCode, first.hashCode, reason: name);
          expect(again.summary.text, first.summary.text, reason: name);
        }
      }
    });

    test('the result does not depend on list type or object identity', () {
      for (final (name, f) in fixtures) {
        final audio = _titles(f['audio']);
        final text = _titles(f['text']);
        final base = alignChapters(audio, text);
        // Fresh String objects, a fixed-length list and an unmodifiable one.
        final copyA = [
          for (final t in audio) String.fromCharCodes(t.codeUnits),
        ];
        final copyT = [for (final t in text) String.fromCharCodes(t.codeUnits)];
        expect(
          alignChapters(
            List<String>.unmodifiable(copyA),
            List<String>.filled(copyT.length, '')..setAll(0, copyT),
          ),
          base,
          reason: name,
        );
        expect(
          alignChapters(
            audio.map((t) => t).toList(growable: false),
            Iterable<String>.generate(text.length, (i) => text[i]).toList(),
          ),
          base,
          reason: name,
        );
      }
    });

    test('unrelated calls in between do not change a result', () {
      final expected = {
        for (final (name, f) in fixtures)
          name: alignChapters(_titles(f['audio']), _titles(f['text'])),
      };
      // Another order, with unrelated alignments run in between.
      for (final (name, f) in fixtures.reversed) {
        alignChapters(_numbered(40), [
          for (var i = 1; i <= 40; i++) 'CHAPTER ${_roman(i)}.',
        ]);
        alignChapters(['The Lamp'], ['The Lamp', 'The Lamp']);
        alignChapters(const [], const []);
        expect(
          alignChapters(_titles(f['audio']), _titles(f['text'])),
          expected[name],
          reason: name,
        );
      }
    });

    test('the matching library has no clock, randomness or locale', () {
      final banned = RegExp(
        r'DateTime|Stopwatch|Random\b|dart:math|Platform\b|Intl\b|'
        r'toLocale|Locale\b|Timer\b|Isolate|identityHashCode',
      );
      for (final f in _matchingSources()) {
        final code = _withoutComments(f.readAsStringSync())
            .replaceAll(_pureMath, '');
        expect(
          banned.allMatches(code).map((m) => m.group(0)),
          isEmpty,
          reason: f.path,
        );
      }
    });
  });

  group('offline matching', () {
    test('matching imports nothing from the network, plugin or IO layers', () {
      final imports = RegExp(
        r'''^(?:import|export)\s+'([^']+)''',
        multiLine: true,
      );
      const allowedDart = {'dart:typed_data', 'dart:async', 'dart:convert'};
      // Relative imports allowed besides the matching folder itself: the
      // title normaliser, the ingest limits and the library and playback
      // data types the audio chapter reader uses, and what the match store
      // (TXT-307) needs: the local database and the text opener's manifest;
      // the points a changed match discards.
      const allowedRelative = {
        '../ingest/limits.dart',
        '../../../library/normalize.dart',
        '../../../library/library_repository.dart',
        '../../../library/db/library_database.dart',
        '../link/companion_text_opener.dart',
        '../link/link_types.dart',
        '../position/correction_points.dart',
        '../position/heard_points.dart',
        '../../../playback/book_source.dart',
        '../../../playback/book_timeline.dart',
        '../../../playback/playback_state.dart',
      };
      const forbiddenWords = [
        'plugin',
        'network',
        'http',
        'download',
        'acquisition',
        'search',
        'transfer',
        'socket',
        'connectivity',
        'platform',
      ];
      for (final f in _matchingSources()) {
        final source = f.readAsStringSync().replaceAll(_pureMath, '');
        for (final m in imports.allMatches(source)) {
          final target = m.group(1)!;
          final reason = '${f.path} imports $target';
          if (target.startsWith('dart:')) {
            expect(allowedDart, contains(target), reason: reason);
          } else if (target.startsWith('package:')) {
            // Only the local database library, for the match store.
            expect(target, 'package:drift/drift.dart', reason: reason);
          } else if (target.contains('/')) {
            expect(allowedRelative, contains(target), reason: reason);
          }
          for (final w in forbiddenWords) {
            expect(target.toLowerCase(), isNot(contains(w)), reason: reason);
          }
        }
      }
    });

    test('alignment runs with no service of any kind present', () {
      // alignChapters is a pure function of two lists: no port, plugin,
      // client or file is passed in, and nothing is registered anywhere.
      final result = alignChapters(
        ['Opening credits', ..._numbered(12)],
        [for (var i = 1; i <= 12; i++) 'CHAPTER ${_roman(i)}.'],
      );
      expect(result.summary.text, '12 of 13 audio chapters matched');
    });
  });

  group('performance', () {
    void expectWithinBudget(String label, void Function() run) {
      final median = _median(run);
      expect(
        median,
        lessThan(_budget),
        reason:
            '$label: median $median (budget $_budget, '
            '${_underGate ? 'loaded gate run' : 'strict run'})',
      );
    }

    test('500 by 500, numbered against Roman numerals', () {
      final audio = _numbered(500);
      final text = [for (var i = 1; i <= 500; i++) 'CHAPTER ${_roman(i)}.'];
      late ChapterAlignment result;
      expectWithinBudget('numbered', () => result = alignChapters(audio, text));
      expect(result.summary.matched, 500);
      expect(result.summary.toCheck, 0);
    });

    test('500 by 500 identical titles "Chapter" on both sides', () {
      final titles = List.filled(500, 'Chapter');
      late ChapterAlignment result;
      expectWithinBudget(
        'identical',
        () => result = alignChapters(titles, titles),
      );
      expect(result.summary.matched, 500);
      for (var i = 0; i < 500; i++) {
        expect(result.textFor(i), i);
      }
    });

    test('500 by 500 distinct unnumbered titles', () {
      final titles = [
        for (var i = 0; i < 500; i++)
          'The ${_words[i % 10]} of ${_words[(i ~/ 10) % 10]} ${_words[i ~/ 100]}',
      ];
      expect(titles.toSet().length, 500);
      late ChapterAlignment result;
      expectWithinBudget(
        'unnumbered',
        () => result = alignChapters(titles, List.of(titles)),
      );
      expect(result.summary.matched, 500);
      for (var i = 0; i < 500; i++) {
        expect(result.textFor(i), i);
      }
    });

    test('1000 by 1000, the limit, completes within a generous bound', () {
      final audio = _numbered(kMaxAlignChapters);
      final text = [
        for (var i = 1; i <= kMaxAlignChapters; i++) 'CHAPTER ${_roman(i)}.',
      ];
      final w = Stopwatch()..start();
      final result = alignChapters(audio, text);
      w.stop();
      expect(result.overLimit, isFalse);
      expect(result.summary.matched, kMaxAlignChapters);
      // Four times the 500 by 500 work; a quadratic matrix of doubles of
      // this size is about 16 MB, so a blown-up memory shape shows as time.
      expect(
        w.elapsed,
        lessThan(
          budget(
            _underGate
                ? const Duration(seconds: 30)
                : const Duration(seconds: 8),
          ),
        ),
      );
    });
  });
}

const _words = [
  'Garden',
  'Harbour',
  'Lantern',
  'Orchard',
  'Quarry',
  'Meadow',
  'Bridge',
  'Cellar',
  'Island',
  'Forge',
];

Iterable<File> _matchingSources() {
  final dir = Directory(
    '${findRepoRootForGolden()}/packages/golpo_core/lib/src/companion/matching',
  );
  return [
    for (final f in dir.listSync())
      if (f is File && f.path.endsWith('.dart')) f,
  ]..sort((a, b) => a.path.compareTo(b.path));
}

String findRepoRootForGolden() => realWorldChapterMatchingFixtureDir().path
    .split('/packages/golpo_core/')
    .first;

String _withoutComments(String source) =>
    source.split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');
