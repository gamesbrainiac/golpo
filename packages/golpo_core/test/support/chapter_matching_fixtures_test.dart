@Timeout(Duration(seconds: 30))
library;

import 'package:test/test.dart';

import 'chapter_matching_fixtures.dart';

List<Map<String, Object?>> _list(Object? v) =>
    (v! as List<Object?>).cast<Map<String, Object?>>();

void main() {
  final names = chapterMatchingFixtureNames();

  test('the golden fixtures the scenarios compare against are present', () {
    expect(
      names,
      containsAll([
        'matching-by-title',
        'matching-by-order',
        'numbering-styles',
        'gutenberg-licence-and-credits',
        'preface-in-both',
        'partial-match',
        'parts-and-chapters',
        'story-collection',
        'files-as-chapters',
        'single-file-no-chapters',
        'manual-rows-survive',
        'credits-unmatched',
        'large-500-by-500',
      ]),
    );
  });

  for (final name in names) {
    test('$name is internally consistent', () {
      final f = loadChapterMatchingFixture(name);
      expect(f['scenarios'], isNotEmpty);
      expect(f['description'], isA<String>());
      if (f.containsKey('cases') || f.containsKey('generate')) return;
      final audio = {for (final a in _list(f['audio'])) a['index']};
      final text = {for (final t in _list(f['text'])) t['index']};
      final expected = f['expected']! as Map<String, Object?>;
      if (!expected.containsKey('summary')) return;
      final pairs = _list(expected['pairs']);
      var lastText = -1;
      var matched = 0;
      var uncertain = 0;
      for (final p in pairs) {
        expect(audio, contains(p['audio']));
        final t = p['text'] as int?;
        if (t == null) {
          expect(p['confidence'], isNull);
          continue;
        }
        expect(text, contains(t));
        expect(t, greaterThan(lastText), reason: 'the order is monotonic');
        lastText = t;
        matched++;
        if (p['confidence'] == 'uncertain') uncertain++;
      }
      final summary = expected['summary']! as Map<String, Object?>;
      expect(summary['matched'], matched);
      expect(summary['toCheck'], uncertain);
      expect(summary['total'], pairs.length);
      final tail = uncertain == 0 ? '' : ', $uncertain to check';
      expect(
        summary['text'],
        '$matched of ${pairs.length} audio chapters matched$tail',
      );
    });
  }
}
