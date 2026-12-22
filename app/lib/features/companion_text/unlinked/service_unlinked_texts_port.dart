/// The production Unlinked texts port over `CompanionTextService`
/// (add-companion-texts task 1.28): the list is the service's unlinked texts
/// query, read again whenever the `companion_texts` or `items` rows change.
library;

import 'dart:async';

import 'package:drift/drift.dart';
import 'package:golpo/features/companion_text/unlinked/unlinked_texts_types.dart';
import 'package:golpo_core/golpo_core.dart';

/// The Unlinked texts port over [service] and [database].
final class ServiceUnlinkedTextsPort implements UnlinkedTextsPort {
  ServiceUnlinkedTextsPort({
    required this.service,
    required LibraryDatabase database,
    required this._changes,
    required this._ready,
  }) : _db = database;

  final CompanionTextService service;
  final LibraryDatabase _db;
  final Stream<void> _changes;
  final Future<void> Function() _ready;

  Future<List<UnlinkedText>> _read() async => [
    for (final t in await service.unlinkedTexts())
      UnlinkedText(
        id: t.id,
        title: t.title,
        format: t.format.wireName.toUpperCase(),
        sizeBytes: t.size,
      ),
  ];

  @override
  Stream<List<UnlinkedText>> watch() {
    late final StreamController<List<UnlinkedText>> controller;
    StreamSubscription<void>? sub;
    var reads = 0;
    Future<void> refresh() async {
      final read = ++reads;
      try {
        final list = await _read();
        if (read == reads && !controller.isClosed) controller.add(list);
      } on Object catch (e, s) {
        if (read == reads && !controller.isClosed) controller.addError(e, s);
      }
    }

    controller = StreamController<List<UnlinkedText>>(
      onListen: () {
        sub = _changes.listen((_) => unawaited(refresh()));
        unawaited(refresh());
      },
      onCancel: () async {
        unawaited(sub?.cancel());
        await controller.close();
      },
    );
    return controller.stream;
  }

  @override
  Future<List<LinkableBook>> booksWithoutText() async {
    final linked = _db.selectOnly(_db.companionTexts)
      ..addColumns([_db.companionTexts.bookId])
      ..where(_db.companionTexts.bookId.isNotNull());
    final rows =
        await (_db.select(_db.items)
              ..where(
                (t) =>
                    t.kind.equalsValue(ItemKind.book) &
                    t.id.isNotInQuery(linked),
              )
              ..orderBy([
                (t) => OrderingTerm.asc(t.titleNormalized),
                (t) => OrderingTerm.asc(t.title),
                (t) => OrderingTerm.asc(t.id),
              ]))
            .get();
    return [for (final r in rows) LinkableBook(bookId: r.id, title: r.title)];
  }

  @override
  Future<UnlinkedOutcome> link(String textId, String bookId) async {
    try {
      await _ready();
      final outcome = await service.linkUnlinkedText(textId, bookId: bookId);
      return switch (outcome) {
        CompanionLinked() => UnlinkedOutcome.done,
        CompanionLinkTextUnavailable() => UnlinkedOutcome.notFound,
        // The book got a text meanwhile (another screen) or is gone.
        _ => UnlinkedOutcome.failed,
      };
    } on Object {
      return UnlinkedOutcome.failed;
    }
  }

  @override
  Future<UnlinkedOutcome> delete(String textId) async {
    try {
      await _ready();
      return await service.deleteUnlinkedText(textId)
          ? UnlinkedOutcome.done
          : UnlinkedOutcome.notFound;
    } on Object {
      return UnlinkedOutcome.failed;
    }
  }
}
