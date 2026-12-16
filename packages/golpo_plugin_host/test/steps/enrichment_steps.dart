/// Steps of "Import-time metadata enrichment"
/// (`features/plugin-host-api/entry-points-metadata-enrichment.feature`,
/// task 8.7): a real library database and the real
/// `BookEnrichmentService`, with a fake metadata lookup. A candidate's cover
/// is served by a hermetic HTTPS server ([CoverWorld], task 8.8) and fetched
/// by the real `EnrichmentCoverFetcher`. The import itself is
/// the repository write the importer ends with, followed by the call the app's
/// decorator makes (`afterImport`, not awaited).
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/enrichment_rig.dart';

const _rigKey = 'enrichment.rig';
const _bookKey = 'enrichment.book';
const _importedKey = 'enrichment.importFinished';
const _coversKey = 'enrichment.covers';

Future<EnrichmentRig> _rig(ScenarioContext ctx) async {
  final existing = ctx[_rigKey];
  if (existing != null) return existing as EnrichmentRig;
  final rig = await EnrichmentRig.open();
  addTearDown(() async {
    final gate = rig.gate;
    if (gate != null && !gate.isCompleted) gate.complete();
    await rig.service.whenIdle();
    await rig.close();
  });
  ctx[_rigKey] = rig;
  return rig;
}

Future<void> _import(
  ScenarioContext ctx,
  String title, {
  String? author,
}) async {
  final rig = await _rig(ctx);
  // The device state is read when the lookup runs.
  rig.offline = ctx['deviceOffline'] == true;
  ctx[_bookKey] = (await rig.importBook(title, author: author)).id;
  ctx[_importedKey] = true;
}

Future<LibraryBook> _book(ScenarioContext ctx) async =>
    (await _rig(ctx)).book(ctx[_bookKey]! as String);

/// Registers the enrichment steps.
void registerEnrichmentSteps(StepRegistry registry) {
  registry
    ..given('an enabled metadata plugin whose best candidate is {string} by '
        '{string} with a cover and confidence {double}', (ctx, args) async {
      final rig = await _rig(ctx);
      final world = await CoverWorld.start();
      addTearDown(world.close);
      ctx[_coversKey] = world;
      rig
        ..covers = world.fetcher
        ..answer = [
          candidateOf(
            args[0]! as String,
            args[1]! as String,
            args[2]! as double,
            coverUrl: world.serve('cover.png', pngOf(300, 450)),
          ),
        ];
    })
    ..given('an enabled metadata plugin whose best candidate names the author '
        '{string} with confidence {double}', (ctx, args) async {
      (await _rig(ctx)).answer = [
        candidateOf('Dracula', args[0]! as String, args[1]! as double),
      ];
    })
    ..given('an enabled metadata plugin that takes {int} seconds to answer', (
      ctx,
      args,
    ) async {
      final rig = await _rig(ctx);
      // Twenty seconds is never waited for: the answer stays held until the
      // scenario ends.
      rig
        ..gate = Completer<void>()
        ..answer = [candidateOf('Dracula', 'Bram Stoker', 0.95)];
    })
    ..given('an enabled metadata plugin whose answer is held back', (
      ctx,
      args,
    ) async {
      (await _rig(ctx)).gate = Completer<void>();
    })
    ..when('a file tagged with the author {string} is imported', (
      ctx,
      args,
    ) async {
      await _import(ctx, 'dracula', author: args[0]! as String);
    })
    ..when('the untagged file {string} is imported', (ctx, args) async {
      final name = args[0]! as String;
      await _import(ctx, name.substring(0, name.lastIndexOf('.')));
    })
    ..when('the user sets the book\'s author to {string}', (ctx, args) async {
      final rig = await _rig(ctx);
      await rig.db.customStatement('UPDATE items SET author = ? WHERE id = ?', [
        args[0],
        ctx[_bookKey],
      ]);
    })
    ..when('the held-back lookup returns {string} by {string} with confidence '
        '{double}', (ctx, args) async {
      final rig = await _rig(ctx);
      rig.answer = [
        candidateOf(args[0]! as String, args[1]! as String, args[2]! as double),
      ];
      rig.gate!.complete();
    })
    ..when('the enrichment queue is idle', (ctx, args) async {
      final rig = await _rig(ctx);
      final gate = rig.gate;
      if (gate != null && !gate.isCompleted) {
        // Nothing releases a held lookup here; do not wait for it.
        return;
      }
      await rig.service.whenIdle();
    })
    ..then('the book\'s author is {string}', (ctx, args) async {
      expect((await _book(ctx)).author, args[0]);
    })
    ..then('the book has the candidate\'s cover', (ctx, args) async {
      final world = ctx[_coversKey]! as CoverWorld;
      final book = await _book(ctx);
      expect(book.coverPath, 'Covers/${book.id}.jpg');
      expect(world.https.requestsTo(coverHost), hasLength(1));
      // The stored file is the host's re-encoded JPEG, not the served PNG.
      final stored = await File('${world.root.path}/${book.coverPath}')
          .readAsBytes();
      expect(stored.sublist(0, 3), [0xFF, 0xD8, 0xFF]);
    })
    ..then('the book\'s title is {string}', (ctx, args) async {
      expect((await _book(ctx)).title, args[0]);
    })
    ..then('no enrichment error is reported', (ctx, args) async {
      final rig = await _rig(ctx);
      expect(rig.errors, isEmpty);
      final record = await rig.store.load(
        ctx[_bookKey]! as String,
        rig.plugins.ids.first,
      );
      expect(record?.state, EnrichmentState.unavailable);
    })
    ..then('no later lookup is queued for that book', (ctx, args) async {
      final rig = await _rig(ctx);
      expect(rig.service.pendingCount, 0);
      await rig.service.whenIdle();
      expect(rig.calls, hasLength(1));
    })
    ..then('the import finishes before the lookup ends', (ctx, args) async {
      final rig = await _rig(ctx);
      expect(ctx[_importedKey], isTrue);
      expect(rig.gate!.isCompleted, isFalse);
    })
    ..then('the book is in the library before the lookup ends', (
      ctx,
      args,
    ) async {
      final rig = await _rig(ctx);
      expect(rig.gate!.isCompleted, isFalse);
      expect(await rig.library.getItem(ctx[_bookKey]! as String), isNotNull);
      // The lookup was started, so it really is the lookup that is pending.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(rig.calls, hasLength(1));
    });
}
