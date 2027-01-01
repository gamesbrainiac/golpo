/// Steps of `features/book-summaries/people-and-places-found-by-golpo.feature`.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/summary_rig.dart';
import 'registry.dart';

/// Registers the steps of the people and places found by Golpo.
void registerPeopleAndPlacesSteps(StepRegistry registry) {
  final rigs = Expando<SummaryRig>();
  final ends = Expando<SummaryOutcome>();

  /// Two chapters are heard and a third is not. The story is made and then the
  /// names, as the Recap tab does it.
  Future<void> makeRecap(
    ScenarioContext ctx, {
    required String Function(AskedOf) names,
    String joins = '-',
  }) async {
    final rig = rigs[ctx] = await SummaryRig.create();
    addTearDown(rig.dispose);
    rig
      ..chapters[0][2] = 'That morning Jonathan left Exeter.'
      ..chapters[1][3] = 'The landlord greeted Mr. Harker, called Jonathan.'
      ..chapters[2][0] = 'Only now Lucy appears.'
      ..playChapters(2);
    rig.model!.reply = (a) => switch (a.instruction) {
      NameInstructions.chapter => names(a),
      NameInstructions.join => joins,
      _ => 'A summary.',
    };
    expect(
      await rig.get(const SummarySubject.storySoFar()),
      isA<SummaryReady>(),
    );
    final end = await rig.service.findNames(rig.bookId).outcome;
    if (end != null) ends[ctx] = end;
  }

  Future<RecapReady> recap(ScenarioContext ctx) async =>
      (await rigs[ctx]!.service.recap(rigs[ctx]!.bookId)) as RecapReady;

  bool isFirst(AskedOf a) => a.text.contains('Exeter');

  registry
    ..when('the story so far is made', (ctx, args) async {
      await makeRecap(
        ctx,
        names: (a) => isFirst(a)
            ? 'PERSON | Jonathan | a traveller\nPLACE | Exeter | his home'
            : 'PERSON | Jonathan | a guest',
        joins: '1 | a traveller far from home\n2 | the town he left',
      );
    })
    ..then(
      'the people and places of the chapters heard are listed, each with a '
      'line that says who or what it is',
      (ctx, args) async {
        final names = (await recap(ctx)).names;
        expect(names.isComplete, isTrue);
        expect(
          [
            for (final e in names.entries) [e.kind, e.names, e.line],
          ],
          [
            [
              SummaryKind.character,
              ['Jonathan'],
              'a traveller far from home',
            ],
            [
              SummaryKind.place,
              ['Exeter'],
              'the town he left',
            ],
          ],
        );
      },
    )
    ..when(
      'the model names someone who does not occur in the text heard so far',
      (ctx, args) async {
        await makeRecap(
          ctx,
          names: (_) => 'PERSON | Lucy | his friend\nPERSON | Jonathan | he',
        );
      },
    )
    ..then('that name is not listed', (ctx, args) async {
      expect(
        [for (final e in (await recap(ctx)).names.entries) ...e.names],
        ['Jonathan'],
      );
    })
    ..when(
      'the text heard calls one person "Jonathan" and "Mr. Harker" and the '
      'model joins them',
      (ctx, args) async {
        await makeRecap(
          ctx,
          names: (a) => isFirst(a)
              ? 'PERSON | Jonathan | a traveller'
              : 'PERSON | Mr. Harker | a guest who is called Jonathan',
          joins: '1, 2 | a traveller, guest of the landlord',
        );
      },
    )
    ..then('the list has one entry for that person', (ctx, args) async {
      final entry = (await recap(ctx)).names.entries.single;
      expect(entry.names, unorderedEquals(['Jonathan', 'Mr. Harker']));
      expect(entry.line, 'a traveller, guest of the landlord');
    })
    ..when('the model answers with names that Golpo cannot read', (
      ctx,
      args,
    ) async {
      await makeRecap(ctx, names: (_) => 'They are Jonathan and a landlord.');
    })
    ..then('the summary of the chapter is kept and no name is made up', (
      ctx,
      args,
    ) async {
      expect(ends[ctx], isA<SummaryServerFailed>());
      final state = await recap(ctx);
      for (final chapter in [0, 1]) {
        expect(state.summaryOf(SummarySubject.chapter(chapter)), isNotNull);
      }
      expect(state.summaryOf(const SummarySubject.storySoFar()), isNotNull);
      expect(state.names.entries, isEmpty);
      expect(state.names.missing, [0, 1]);
    });
}
