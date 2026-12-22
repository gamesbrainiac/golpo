/// What the "Choose an audiobook" sheet asks of the app (add-companion-texts
/// task 1.20): the library's books with the state of their text, and the
/// texts on the device. Starting the download and linking a stored text go
/// through the Link a text port (`LinkTextPort`), not through this one.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';

/// Where a book stands about a text.
enum ChooseBookTextState { none, hasText, downloading }

/// One audiobook of the library.
final class ChooseBook {
  const ChooseBook({
    required this.id,
    required this.title,
    this.author,
    this.state = ChooseBookTextState.none,
  });

  final String id;
  final String title;
  final String? author;
  final ChooseBookTextState state;

  /// The sheet's ranking input.
  RankableBook get rankable => (id: id, title: title, author: author);
}

/// The library and the device, read once when the sheet opens.
final class ChooseAudiobookData {
  const ChooseAudiobookData({this.books = const [], this.texts = const []});

  final List<ChooseBook> books;

  /// Every text stored on the device, linked or not.
  final List<CompanionTextLink> texts;

  /// The text linked to [bookId], or null.
  CompanionTextLink? linkedTo(String bookId) {
    for (final t in texts) {
      if (t.bookId == bookId) return t;
    }
    return null;
  }
}

abstract interface class ChooseAudiobookPort {
  /// Reads the library and the device. Throws when the library cannot be
  /// read.
  Future<ChooseAudiobookData> load();
}

/// The port of this scope; tests override it.
final chooseAudiobookPortProvider = Provider<ChooseAudiobookPort>(
  (ref) => DeferredChooseAudiobookPort(
    companion: ref.watch(companionTextCompositionProvider.future),
    downloads: ref.watch(downloadsCompositionProvider.future),
    repository: ref.watch(libraryRepositoryProvider.future),
  ),
);

/// The port over the (future) compositions.
final class DeferredChooseAudiobookPort implements ChooseAudiobookPort {
  DeferredChooseAudiobookPort({
    required this.companion,
    required this.downloads,
    required this.repository,
  }) {
    unawaited(companion.then<void>((_) {}, onError: (Object _) {}));
    unawaited(downloads.then<void>((_) {}, onError: (Object _) {}));
  }

  final Future<CompanionTextComposition> companion;
  final Future<DownloadsComposition> downloads;
  final Future<LibraryRepository> repository;

  @override
  Future<ChooseAudiobookData> load() async {
    final repo = await repository;
    final books = <LibraryBook>[];
    final pending = <String?>[null];
    while (pending.isNotEmpty) {
      for (final child in await repo.listChildren(pending.removeLast())) {
        switch (child) {
          case LibraryFolder():
            pending.add(child.id);
          case LibraryBook():
            books.add(child);
        }
      }
    }
    var linked = <String, CompanionTextLink>{};
    var stored = <CompanionTextLink>[];
    try {
      final composition = await companion;
      await composition.launch();
      linked = await composition.service.linkedTexts();
      stored = [...linked.values, ...await composition.service.unlinkedTexts()];
    } on Object catch (e) {
      logCompanionTextProblem('Texts of the device could not be read', e);
    }
    final downloading = <String>{};
    try {
      final composition = await downloads;
      for (final i in await composition.controller.snapshot()) {
        final e = i.entry;
        if (e.kind == DownloadKind.text &&
            e.state != DownloadEntryState.finished &&
            e.targetBookId != null) {
          downloading.add(e.targetBookId!);
        }
      }
    } on Object catch (e) {
      logCompanionTextProblem('Text downloads could not be read', e);
    }
    return ChooseAudiobookData(
      books: [
        for (final b in books)
          ChooseBook(
            id: b.id,
            title: b.title,
            author: b.author,
            state: linked.containsKey(b.id)
                ? ChooseBookTextState.hasText
                : downloading.contains(b.id)
                ? ChooseBookTextState.downloading
                : ChooseBookTextState.none,
          ),
      ],
      texts: stored,
    );
  }
}
