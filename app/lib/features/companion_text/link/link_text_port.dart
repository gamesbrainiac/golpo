/// What the Link a text screen asks of the app (add-companion-texts task
/// 1.17): the book, the texts already on the device, linking a stored text,
/// starting a download and choosing a file. The production port is over the
/// companion text composition, the download pipeline and the library; tests
/// fake it.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/companion_text/link/link_text_strings.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';

/// The audiobook the screen is for.
final class LinkTextBook {
  const LinkTextBook({required this.id, required this.title, this.author});

  final String id;
  final String title;
  final String? author;
}

/// The texts on the device that matter to one audiobook.
final class LinkTextDevice {
  const LinkTextDevice({this.unlinked = const [], this.current});

  /// Every text no audiobook is linked to.
  final List<CompanionTextLink> unlinked;

  /// The text this audiobook has now, or null.
  final CompanionTextLink? current;
}

/// How a link or a download start ended.
sealed class LinkTextResult {
  const LinkTextResult();
}

/// The text is linked (a stored one) or downloading (a chosen one).
final class LinkTextDone extends LinkTextResult {
  const LinkTextDone(this.message);

  /// What the user is told.
  final String message;
}

/// Nothing changed; [message] says why.
final class LinkTextFailed extends LinkTextResult {
  const LinkTextFailed(this.message);

  final String message;
}

/// The app-facing interface of the Link a text screen.
abstract interface class LinkTextPort {
  /// The audiobook, or null when it is gone.
  Future<LinkTextBook?> book(String bookId);

  /// The texts on the device, live: emits the current ones first.
  Stream<LinkTextDevice> watchDevice(String bookId);

  /// Links the stored, unlinked text [textId] to [bookId] (no download, no
  /// copy). [replace] when the book has a text the user agreed to replace.
  Future<LinkTextResult> linkStored(
    String textId,
    String bookId, {
    required bool replace,
  });

  /// Starts the download of [choice] for its book.
  Future<LinkTextResult> download(TextDownloadChoice choice);

  /// Picks a file and links it ("Choose a file").
  Future<CardActionResult> chooseFile(String bookId);
}

/// The port of this scope; tests override it.
final linkTextPortProvider = Provider<LinkTextPort>(
  (ref) => DeferredLinkTextPort(
    companion: ref.watch(companionTextCompositionProvider.future),
    downloads: ref.watch(downloadsCompositionProvider.future),
    repository: ref.watch(libraryRepositoryProvider.future),
  ),
);

/// The port over the (future) compositions: every call waits for them, and a
/// failed build answers "That did not work".
final class DeferredLinkTextPort implements LinkTextPort {
  DeferredLinkTextPort({
    required this.companion,
    required this.downloads,
    required this.repository,
  }) {
    // A failed build is reported by each call, not here.
    unawaited(companion.then<void>((_) {}, onError: (Object _) {}));
    unawaited(downloads.then<void>((_) {}, onError: (Object _) {}));
  }

  final Future<CompanionTextComposition> companion;
  final Future<DownloadsComposition> downloads;
  final Future<LibraryRepository> repository;

  @override
  Future<LinkTextBook?> book(String bookId) async {
    final details = await (await repository).getBook(bookId);
    if (details == null) return null;
    return LinkTextBook(
      id: bookId,
      title: details.book.title,
      author: details.book.author,
    );
  }

  @override
  Stream<LinkTextDevice> watchDevice(String bookId) async* {
    final CompanionTextComposition composition;
    try {
      composition = await companion;
    } on Object catch (e) {
      logCompanionTextProblem('Companion texts are not available', e);
      yield const LinkTextDevice();
      return;
    }
    await composition.launch();
    Future<LinkTextDevice> read() async => LinkTextDevice(
      unlinked: await composition.service.unlinkedTexts(),
      current: await composition.service.linkOf(bookId),
    );
    yield await read();
    await for (final _ in composition.changes) {
      yield await read();
    }
  }

  @override
  Future<LinkTextResult> linkStored(
    String textId,
    String bookId, {
    required bool replace,
  }) async {
    try {
      final composition = await companion;
      await composition.launch();
      final outcome = await composition.service.linkUnlinkedText(
        textId,
        bookId: bookId,
        replace: replace,
      );
      if (outcome is CompanionLinked) {
        final title = (await book(bookId))?.title ?? '';
        return LinkTextDone(LinkTextStrings.linked(title));
      }
      return const LinkTextFailed(LinkTextStrings.retryDownload);
    } on Object {
      return const LinkTextFailed(LinkTextStrings.retryDownload);
    }
  }

  @override
  Future<LinkTextResult> download(TextDownloadChoice choice) async {
    try {
      final composition = await downloads;
      // One text download per audiobook at a time; the same text again is
      // the starter's "already downloading".
      for (final i in await composition.controller.snapshot()) {
        final e = i.entry;
        if (e.kind == DownloadKind.text &&
            e.targetBookId == choice.bookId &&
            e.state != DownloadEntryState.finished &&
            (e.pluginId != choice.pluginId || e.itemId != choice.itemId)) {
          return const LinkTextFailed(LinkTextStrings.anotherDownloading);
        }
      }
      return switch (await composition.textStarter.start(choice)) {
        TextDownloadQueued(:final alreadyQueued) => LinkTextDone(
          alreadyQueued
              ? LinkTextStrings.alreadyDownloading(choice.bookTitle)
              : LinkTextStrings.downloading(choice.bookTitle),
        ),
        TextDownloadWillRetry() => const LinkTextFailed(
          LinkTextStrings.sourceUnavailable,
        ),
        TextDownloadRefused(:final message) => LinkTextFailed(message),
        TextDownloadForOtherBook() => const LinkTextFailed(
          LinkTextStrings.otherBook,
        ),
      };
    } on Object {
      return const LinkTextFailed(LinkTextStrings.retryDownload);
    }
  }

  @override
  Future<CardActionResult> chooseFile(String bookId) async {
    try {
      final composition = await companion;
      final port = composition.cardPort;
      return await composition.service.linkOf(bookId) == null
          ? await port.addFile(bookId)
          : await port.change(bookId);
    } on Object {
      return CardActionResult.failed;
    }
  }
}
