// Lookups the user starts and matches the user chooses (MET-302,
// complete-book-details design D1, D2 and D4).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/enrichment_rig.dart';

const _tenHours = Duration(hours: 10);

PluginMetadataCandidate _match({
  String id = 'c1',
  Duration? length = _tenHours,
  double confidence = 0.9,
  List<String> narrators = const ['Reader'],
  String? publisher,
  String? description,
}) => candidateOf(
  'Dracula',
  'Bram Stoker',
  confidence,
  id: id,
  length: length,
  narrators: narrators,
  publisher: publisher,
  description: description,
);

void main() {
  late EnrichmentRig rig;

  setUp(() async => rig = await EnrichmentRig.open(pluginIds: ['a', 'b']));
  tearDown(() async {
    await rig.service.whenIdle();
    expect(rig.errors, isEmpty);
    await rig.close();
  });

  Future<BookLookup> find(String id, {Set<String>? only}) =>
      rig.service.lookUp(id, only: only, onlyMissing: true, mayWait: true);

  group('how it ended', () {
    test('filled', () async {
      rig.answer = [_match()];
      final id = (await rig.addBook('dracula')).id;
      expect((await find(id)).outcome, BookLookupOutcome.filled);
      expect((await rig.metadata(id)).narrators.value, ['Reader']);
    });

    test('a match that adds nothing is nothing found', () async {
      rig.answer = [_match()];
      final id = (await rig.addBook('dracula')).id;
      await find(id);
      expect((await find(id)).outcome, BookLookupOutcome.nothingFound);
    });

    test('another length is offered', () async {
      rig.answer = [_match(length: const Duration(hours: 5))];
      final id = (await rig.addBook('dracula')).id;
      expect((await find(id)).outcome, BookLookupOutcome.needsChoice);
    });

    test('no match, no answer, no book', () async {
      final id = (await rig.addBook('dracula')).id;
      expect((await find(id)).outcome, BookLookupOutcome.nothingFound);
      rig.offline = true;
      expect((await find(id)).outcome, BookLookupOutcome.failed);
      expect((await find('gone')).outcome, BookLookupOutcome.gone);
    });
  });

  test('a book from a plugin is looked up when the user asks', () async {
    rig.answer = [_match(length: null)];
    final book = await rig.library.createBook(
      const NewBook(title: 'Dracula', sourceId: 'org.example.store'),
    );
    await find(book.id);
    expect(rig.calls, isNotEmpty);
    expect((await rig.metadata(book.id)).author.value, 'Bram Stoker');
  });

  test('only the named plugins are asked', () async {
    final id = (await rig.addBook('dracula')).id;
    await find(id, only: {'b'});
    expect(rig.calls.map((c) => c.$1), ['b']);
  });

  test('nothing is sent for a book that lacks nothing or whose empty fields '
      'the user cleared', () async {
    final id = (await rig.addBook('dracula', author: 'Bram Stoker')).id;
    await rig.library.updateBookDetails(
      id,
      coverPath: const FieldChange(null),
      narrators: const FieldChange(['Me']),
      series: const FieldChange(null),
      description: const FieldChange(null),
      publisher: const FieldChange(null),
      releaseDate: const FieldChange(null),
      language: const FieldChange(null),
    );
    expect((await find(id)).outcome, BookLookupOutcome.nothingMissing);
    expect(rig.calls, isEmpty);
  });

  test(
    'a plugin that needs a sign-in is named, the others are asked',
    () async {
      rig.failures['a'] = const GatewayError(
        code: GatewayErrorCode.authRequired,
        pluginId: 'a',
      );
      rig.answers['b'] = [_match()];
      final id = (await rig.addBook('dracula')).id;
      final result = await find(id);
      expect(result.outcome, BookLookupOutcome.filled);
      expect(result.signInNeeded, {'a'});
    },
  );

  group('a plugin that asks to wait', () {
    setUp(() {
      rig.failures['a'] = const GatewayError(
        code: GatewayErrorCode.rateLimited,
        pluginId: 'a',
        retryAfterSeconds: 90,
      );
    });

    test('ends the lookup with its time and leaves the way free', () async {
      final id = (await rig.addBook('dracula')).id;
      final result = await find(id);
      expect(result.outcome, isNull);
      expect(result.wait, (pluginId: 'a', time: const Duration(seconds: 90)));
      expect(rig.service.pendingCount, 0);
      // Asked again afterwards, not skipped as in the queue of an import.
      rig.failures.clear();
      rig.answer = [_match()];
      expect((await find(id)).outcome, BookLookupOutcome.filled);
    });

    test('without a time the default is used', () async {
      rig.failures['a'] = const GatewayError(
        code: GatewayErrorCode.rateLimited,
        pluginId: 'a',
      );
      final id = (await rig.addBook('dracula')).id;
      expect((await find(id)).wait?.time, gatewayDefaultBackoff);
    });

    test('counts as no answer in a single lookup', () async {
      rig.answers['b'] = [_match()];
      final id = (await rig.addBook('dracula')).id;
      final result = await rig.service.lookUp(id);
      expect(result.outcome, BookLookupOutcome.filled);
    });
  });

  test('the user goes before waiting imports, one book at a time', () async {
    final gate = rig.gate = Completer<void>();
    await rig.importBook('one');
    await rig.importBook('two');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final mine = (await rig.addBook('mine')).id;
    final result = find(mine);
    expect(rig.calls, hasLength(1));
    gate.complete();
    await result;
    await rig.service.whenIdle();
    expect(rig.calls.map((c) => c.$2.title).toSet().toList(), [
      'one',
      'mine',
      'two',
    ]);
  });

  group('a match the user chose', () {
    Future<String> offered(List<PluginMetadataCandidate> matches) async {
      rig.answers['a'] = matches;
      final id = (await rig.addBook('dracula')).id;
      await find(id);
      return id;
    }

    test('adds its details with the plugin as their source', () async {
      final id = await offered([
        _match(length: null, publisher: 'P', description: '<p>About</p>'),
      ]);
      expect(await rig.service.applyChoice(id, 'a', 'c1'), isTrue);
      final d = await rig.metadata(id);
      expect(d.narrators.value, ['Reader']);
      expect(d.publisher.value, 'P');
      expect(d.description.value, 'About');
      expect(d.publisher.source, const DetailSource.plugin('a'));
    });

    test(
      'never replaces what the user edited or cleared, or the file',
      () async {
        final id = await offered([
          _match(length: null, publisher: 'P', description: 'About'),
        ]);
        await rig.library.fillMissingDetails(
          id,
          details: const BookDetailValues(narrators: ['From file']),
          source: const DetailSource.file(),
        );
        await rig.library.updateBookDetails(
          id,
          publisher: const FieldChange('Mine'),
          description: const FieldChange(null),
        );
        await rig.service.applyChoice(id, 'a', 'c1');
        final d = await rig.metadata(id);
        expect(d.narrators.value, ['From file']);
        expect(d.publisher.value, 'Mine');
        expect(d.description.isCleared, isTrue);
      },
    );

    test('takes the place of another edition a plugin filled', () async {
      final id = await offered([
        _match(publisher: 'P', description: 'About'),
        _match(
          id: 'other',
          length: const Duration(hours: 5),
          narrators: ['Other'],
        ),
      ]);
      expect((await rig.metadata(id)).publisher.value, 'P');
      await rig.service.applyChoice(id, 'a', 'other');
      final d = await rig.metadata(id);
      expect(d.narrators.value, ['Other']);
      // The publisher belonged to the other recording; the text did not.
      expect(d.publisher.value, isNull);
      expect(d.publisher.isCleared, isFalse);
      expect(d.description.value, 'About');
    });

    test('that is no longer kept is refused', () async {
      final id = await offered([]);
      expect(await rig.service.applyChoice(id, 'a', 'c1'), isFalse);
    });
  });
}
