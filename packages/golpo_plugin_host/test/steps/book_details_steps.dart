/// Steps of `features/book-details/filling-missing-details.feature` (task
/// MET-301): a real library database and the real `BookEnrichmentService`,
/// with a fake metadata lookup.
library;

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/enrichment_rig.dart';

const _rigKey = 'bookDetails.rig';
const _bookKey = 'bookDetails.book';
const _length = Duration(hours: 10);

EnrichmentRig _rig(ScenarioContext ctx) => ctx[_rigKey]! as EnrichmentRig;

String _bookId(ScenarioContext ctx) => ctx[_bookKey]! as String;

/// A book of [_length] in a new library.
Future<void> _start(ScenarioContext ctx, {String? author}) async {
  final rig = await EnrichmentRig.open();
  addTearDown(() async {
    await rig.service.whenIdle();
    await rig.close();
  });
  ctx[_rigKey] = rig;
  ctx[_bookKey] = (await rig.addBook('Dracula', author: author)).id;
}

Future<void> _match(ScenarioContext ctx, PluginMetadataCandidate match) async {
  final rig = _rig(ctx)..answer = [match];
  await rig.lookUp(_bookId(ctx));
  expect(rig.errors, isEmpty);
}

Future<void> _expectOffered(ScenarioContext ctx) async {
  final rig = _rig(ctx);
  final record = (await rig.store.load(_bookId(ctx), 'a'))!;
  expect(record.state, EnrichmentState.needsChoice);
  expect(record.candidates, rig.answer);
}

/// Registers the steps for filling missing details.
void registerBookDetailsSteps(StepRegistry registry) {
  registry
    ..when('a sure match offers a narrator and a publisher for a book whose '
        'narrator the user has edited', (ctx, args) async {
      await _start(ctx, author: 'Bram Stoker');
      await _rig(ctx).library.updateBookDetails(
        _bookId(ctx),
        narrators: const FieldChange(['My Narrator']),
      );
      await _match(
        ctx,
        candidateOf(
          'Dracula',
          'Bram Stoker',
          0.95,
          length: _length,
          narrators: ['Another Narrator'],
          publisher: 'A Publisher',
        ),
      );
    })
    ..then('the publisher is filled and the narrator stays', (ctx, args) async {
      final details = await _rig(ctx).metadata(_bookId(ctx));
      expect(details.publisher.value, 'A Publisher');
      expect(details.publisher.source, const DetailSource.plugin('a'));
      expect(details.narrators.value, ['My Narrator']);
      expect(details.narrators.source, const DetailSource.user());
    })
    ..when('a match has the same title and author but a length more than 2 '
        'percent away from the audio', (ctx, args) async {
      await _start(ctx, author: 'Bram Stoker');
      await _match(
        ctx,
        candidateOf(
          'Dracula',
          'Bram Stoker',
          0.95,
          length: _length * 1.021,
          narrators: ['Another Narrator'],
          publisher: 'A Publisher',
          description: 'About the book.',
        ),
      );
    })
    ..then('nothing is filled and the match is offered for the user to '
        'choose', (ctx, args) async {
      final details = await _rig(ctx).metadata(_bookId(ctx));
      for (final field in MissingDetail.values) {
        if (field == MissingDetail.author) continue;
        expect(details[field].value, isNull, reason: field.name);
      }
      await _expectOffered(ctx);
    })
    ..given('a book whose description the user has cleared', (ctx, args) async {
      await _start(ctx, author: 'Bram Stoker');
      await _rig(ctx).library.updateBookDetails(
        _bookId(ctx),
        description: const FieldChange(null),
      );
    })
    ..when('a sure match offers a description', (ctx, args) async {
      await _match(
        ctx,
        candidateOf(
          'Dracula',
          'Bram Stoker',
          0.95,
          length: _length,
          publisher: 'A Publisher',
          description: 'About the book.',
        ),
      );
    })
    ..then('the description stays empty', (ctx, args) async {
      final details = await _rig(ctx).metadata(_bookId(ctx));
      expect(details.description.value, isNull);
      expect(details.description.isCleared, isTrue);
      // The match itself was applied.
      expect(details.publisher.value, 'A Publisher');
    })
    ..given('a book without an author and a narrator', (ctx, args) async {
      await _start(ctx);
    })
    ..when('a sure match without a length offers both', (ctx, args) async {
      await _match(
        ctx,
        candidateOf(
          'Dracula',
          'Bram Stoker',
          0.95,
          narrators: ['Another Narrator'],
        ),
      );
    })
    ..then('the author is filled and the narrator is offered for the user to '
        'choose', (ctx, args) async {
      final details = await _rig(ctx).metadata(_bookId(ctx));
      expect(details.author.value, 'Bram Stoker');
      expect(details.author.source, const DetailSource.plugin('a'));
      expect(details.narrators.value, isNull);
      await _expectOffered(ctx);
    });
}
