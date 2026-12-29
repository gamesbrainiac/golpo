// Filling every missing detail from one candidate (MET-301,
// complete-book-details design D1 to D3): which candidate counts, what it
// fills, and what is left out of a plugin's answer.
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/enrichment/candidate_details.dart';
import 'package:test/test.dart';

import '../support/enrichment_rig.dart';

const _tenHours = Duration(hours: 10);
const _fromA = DetailSource.plugin('a');

PluginMetadataCandidate _edition(
  String narrator, {
  Duration? length = _tenHours,
  double confidence = 0.9,
}) => candidateOf(
  'Dracula',
  'Bram Stoker',
  confidence,
  id: narrator,
  length: length,
  narrators: [narrator],
  publisher: 'Publisher of $narrator',
);

void main() {
  late EnrichmentRig rig;

  setUp(() async => rig = await EnrichmentRig.open(pluginIds: ['a', 'b']));
  tearDown(() async {
    await rig.service.whenIdle();
    await rig.close();
  });

  Future<EnrichmentState?> state(String id, String plugin) async =>
      (await rig.store.load(id, plugin))?.state;

  test('one match fills every missing detail and names its plugin', () async {
    rig.answer = [
      candidateOf(
        'Dracula',
        'Bram Stoker',
        0.9,
        length: _tenHours,
        narrators: ['One', 'Two'],
        description: 'About it.',
        publisher: 'P',
        releaseDate: const PluginReleaseDate(2020, 5),
        language: 'en',
        series: const PluginSeries(name: 'S', position: 2),
      ),
    ];
    final id = (await rig.addBook('dracula')).id;
    await rig.lookUp(id);
    final d = await rig.metadata(id);
    expect(d.author.value, 'Bram Stoker');
    expect(d.narrators.value, ['One', 'Two']);
    expect(d.series.value, const BookSeries('S', '2'));
    expect(d.description.value, 'About it.');
    expect(d.publisher.value, 'P');
    expect(d.releaseDate.value, '2020-05');
    expect(d.language.value, 'en');
    for (final field in MissingDetail.values) {
      if (field == MissingDetail.cover || field == MissingDetail.isbn) continue;
      expect(d[field].source, _fromA, reason: field.name);
    }
    expect(await state(id, 'a'), EnrichmentState.applied);
    expect(rig.calls.map((c) => c.$1), ['a']);

    // Because the source is kept, the plugin's values can be taken back.
    await rig.library.removePluginDetails('a');
    final after = await rig.metadata(id);
    for (final field in MissingDetail.values) {
      expect(after[field].value, isNull, reason: field.name);
    }
  });

  test('the edition closest in length wins, not the first', () async {
    rig.answer = [
      _edition('dramatised', length: const Duration(hours: 6)),
      _edition('close', length: _tenHours * 1.015),
      _edition('closest', length: _tenHours * 0.995, confidence: 0.85),
      _edition('unsure', confidence: 0.79),
      _edition('no length', length: null, confidence: 0.95),
    ];
    final id = (await rig.addBook('Dracula')).id;
    await rig.lookUp(id);
    final d = await rig.metadata(id);
    expect(d.narrators.value, ['closest']);
    expect(d.publisher.value, 'Publisher of closest');
  });

  for (final (factor, filled) in [
    (0.98, true),
    (1.02, true),
    (0.979, false),
    (1.021, false),
  ]) {
    test('a length of $factor times the audio is '
        '${filled ? 'the same' : 'another'} recording', () async {
      rig.answer = [_edition('N', length: _tenHours * factor)];
      final id = (await rig.addBook('Dracula')).id;
      await rig.lookUp(id);
      final d = await rig.metadata(id);
      expect(d.narrators.value, filled ? ['N'] : null);
      expect(d.author.value, filled ? 'Bram Stoker' : null);
      expect(
        await state(id, 'a'),
        filled ? EnrichmentState.applied : EnrichmentState.needsChoice,
      );
    });
  }

  test('audio of unknown length: a match with a length is offered', () async {
    rig.answer = [_edition('N')];
    final id = (await rig.addBook('Dracula', length: Duration.zero)).id;
    await rig.lookUp(id);
    expect((await rig.metadata(id)).narrators.value, isNull);
    expect(await state(id, 'a'), EnrichmentState.needsChoice);
  });

  test('a match by length of a later plugin comes before one without a '
      'length', () async {
    rig.answers['a'] = [
      candidateOf('Dracula', 'B. Stoker', 0.95, narrators: ['A']),
    ];
    rig.answers['b'] = [_edition('B')];
    final id = (await rig.addBook('dracula')).id;
    await rig.lookUp(id);
    final d = await rig.metadata(id);
    expect(d.author.value, 'Bram Stoker');
    expect(d.author.source, const DetailSource.plugin('b'));
    expect(d.narrators.value, ['B']);
    // Nothing is left to choose from the first.
    expect(await state(id, 'a'), EnrichmentState.applied);
    expect(await state(id, 'b'), EnrichmentState.applied);
  });

  test('without lengths author and cover are all: nothing is left to choose '
      'when the match offers no more', () async {
    rig.answer = [candidateOf('Dracula', 'Bram Stoker', 0.9)];
    final id = (await rig.addBook('dracula')).id;
    await rig.lookUp(id);
    expect((await rig.metadata(id)).author.source, _fromA);
    expect(await state(id, 'a'), EnrichmentState.applied);
  });

  test('a later lookup does not mix in another edition', () async {
    rig.answer = [
      candidateOf(
        'Dracula',
        'Bram Stoker',
        0.9,
        length: _tenHours,
        narrators: ['First'],
      ),
    ];
    final id = (await rig.addBook('Dracula')).id;
    await rig.lookUp(id);
    rig.answer = [_edition('Second')];
    await rig.lookUp(id);
    var d = await rig.metadata(id);
    expect(d.narrators.value, ['First']);
    expect(d.publisher.value, isNull);
    expect(await state(id, 'a'), EnrichmentState.needsChoice);

    // The same edition with one more detail fills that one.
    rig.answer = [_edition('First')];
    await rig.lookUp(id);
    d = await rig.metadata(id);
    expect(d.publisher.value, 'Publisher of First');
  });

  test("the file's values stay and only gaps are filled", () async {
    final id = (await rig.addBook('Dracula')).id;
    await rig.library.fillMissingDetails(
      id,
      details: const BookDetailValues(narrators: ['From the file']),
      source: const DetailSource.file(),
    );
    rig.answer = [_edition('N')];
    await rig.lookUp(id);
    final d = await rig.metadata(id);
    expect(d.narrators.value, ['From the file']);
    expect(d.publisher.value, 'Publisher of N');
  });

  test('a known ISBN is sent, the length of the audio is not', () async {
    final id = (await rig.addBook('Dracula', author: 'Bram Stoker')).id;
    await rig.library.updateBookDetails(
      id,
      isbn: const FieldChange('978-0-14-143984-6'),
    );
    await rig.lookUp(id);
    final query = rig.calls.first.$2;
    expect(query.title, 'Dracula');
    expect(query.authors, ['Bram Stoker']);
    expect(query.isbn, '9780141439846');
    expect(query.asin, isNull);
  });

  test('a bad value is left out and the rest is kept', () async {
    rig.answer = [
      candidateOf(
        'Dracula',
        'Bram\u202E \u0000Stoker',
        0.9,
        length: _tenHours,
        narrators: ['\u0007', 'x' * 201, for (var i = 0; i < 500; i++) 'N$i'],
        description: '<p>One &amp; two</p><script>bad()</script>\u0000<b>3</b>',
        publisher: 'p' * 201,
        releaseDate: const PluginReleaseDate(2999),
        language: 'not a language',
        series: const PluginSeries(name: ' ', position: 3),
      ),
    ];
    final id = (await rig.addBook('dracula')).id;
    await rig.lookUp(id);
    final d = await rig.metadata(id);
    expect(d.author.value, 'Bram Stoker');
    expect(d.narrators.value, [
      for (var i = 0; i < BookDetailLimits.maxNarrators; i++) 'N$i',
    ]);
    expect(d.description.value, 'One & two\n3');
    expect(d.publisher.value, isNull);
    expect(d.releaseDate.value, isNull);
    expect(d.language.value, isNull);
    expect(d.series.value, isNull);
    expect(rig.errors, isEmpty);
  });

  test('a description over the limit is cut', () async {
    rig.answer = [
      candidateOf(
        'Dracula',
        'Bram Stoker',
        0.9,
        length: _tenHours,
        description: 'd' * 20000,
      ),
    ];
    final id = (await rig.addBook('Dracula')).id;
    await rig.lookUp(id);
    expect(
      (await rig.metadata(id)).description.value,
      hasLength(BookDetailLimits.maxDescriptionLength),
    );
  });

  test('withoutMarkup keeps text that only looks like markup', () {
    expect(withoutMarkup('a < b and c > d'), 'a < b and c > d');
    expect(withoutMarkup('Tom & Jerry <3'), 'Tom & Jerry <3');
    expect(withoutMarkup('&lt;b&gt; is a tag'), '<b> is a tag');
    expect(withoutMarkup('a<br/>b<!-- c -->'), 'a\nb');
    expect(withoutMarkup('&#8217;&#x2019;&#9999999;'), '\u2019\u2019');
    expect(withoutMarkup('<p>a</p>\n\n\n<p>b</p>'), 'a\n\nb');
  });

  test('the number of a series is written without a needless fraction', () {
    BookSeries? series(double? position) => detailValuesOf(
      candidateOf(
        't',
        'a',
        1,
        series: PluginSeries(name: 'S', position: position),
      ),
      now: DateTime.utc(2026),
    ).series;
    expect(series(2), const BookSeries('S', '2'));
    expect(series(1.5), const BookSeries('S', '1.5'));
    expect(series(null), const BookSeries('S'));
    expect(series(double.nan), const BookSeries('S'));
  });

  test('authors that no longer fit into the line are left out', () {
    final c = PluginMetadataCandidate(
      confidence: 1,
      details: PluginBookDetails(
        item: PluginBookItem(
          id: 'x',
          title: 't',
          authors: ['A', 'b' * 199, 'C'],
          availability: const FreeAvailability(),
        ),
      ),
    );
    expect(authorLineOf(c), 'A, C');
  });
}
