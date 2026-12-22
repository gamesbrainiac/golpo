// Choosing a text result on the app's real compositions (task 1.17 of
// add-companion-texts): the Link a text port starts a `text` download for the
// book through the real download manager, the descriptor has no size (like
// Project Gutenberg's), and the entry ends linked. The plugin side is
// scripted; everything else is real.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/companion_text/link/link_text_port.dart';
import 'package:golpo/features/companion_text/text_download_card.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/companion_text_wiring_rig.dart' show wiringEpub;
import '../../support/downloads_wiring_rig.dart';
import '../../support/range_file_server.dart';

TextDownloadDescriptor _sizeless(Uri url) => TextDownloadDescriptor(
  file: TextDownloadFile(url: url),
  format: TextFormat.epub,
);

void main() {
  late WiringRig rig;

  setUp(() async {
    rig = await WiringRig.start();
    addTearDown(() => rig.close());
  });

  test('a chosen text downloads without a declared size and links', () async {
    await rig.launch();
    final repository = await rig.container.read(
      libraryRepositoryProvider.future,
    );
    final book = await repository.createBook(
      const NewBook(title: 'Dracula', author: 'Bram Stoker'),
    );
    final bytes = wiringEpub();
    rig.server.files['dracula.epub'] = ServedFile(bytes);
    rig.plugins.textAnswers['g345'] = StartDescriptorFetched(
      textDescriptorToDownload(_sizeless(rig.server.url('dracula.epub'))),
    );
    final port = rig.container.read(linkTextPortProvider);

    expect((await port.book(book.id))!.title, 'Dracula');
    final result = await port.download(
      TextDownloadChoice(
        pluginId: wiringPluginId,
        itemId: 'g345',
        format: TextFormat.epub,
        bookId: book.id,
        bookTitle: 'Dracula',
      ),
    );
    expect(result, isA<LinkTextDone>());
    await rig.entryIn('Text for Dracula', DownloadEntryState.finished);

    final companion = await rig.container.read(
      companionTextCompositionProvider.future,
    );
    final link = await companion.service.linkOf(book.id);
    expect(link, isNotNull);
    expect(link!.pluginItemId, 'g345');
    expect(link.size, bytes.length);
    expect(rig.plugins.textCalls, ['g345']);
    expect(rig.stagedFilesLeft(), isEmpty);
    expect(await rig.libraryBooks(), hasLength(1));
    // What the Link a text screen shows about the device now.
    final device = await port.watchDevice(book.id).first;
    expect(device.current!.id, link.id);
  });

  test('a plugin that refuses the descriptor starts nothing', () async {
    await rig.launch();
    final repository = await rig.container.read(
      libraryRepositoryProvider.future,
    );
    final book = await repository.createBook(const NewBook(title: 'Dracula'));
    final port = rig.container.read(linkTextPortProvider);
    final result = await port.download(
      TextDownloadChoice(
        pluginId: wiringPluginId,
        itemId: 'missing',
        format: TextFormat.txt,
        bookId: book.id,
        bookTitle: 'Dracula',
      ),
    );
    expect(result, isA<LinkTextFailed>());
    expect(await rig.controller.items.first, isEmpty);
  });

  // Task 1.19: the card follows the download on the real compositions.
  group('the card follows a text download', () {
    Future<String> bookOf(String title) async {
      final repository = await rig.container.read(
        libraryRepositoryProvider.future,
      );
      return (await repository.createBook(NewBook(title: title))).id;
    }

    TextDownloadChoice choice(String bookId, {String item = 'g345'}) =>
        TextDownloadChoice(
          pluginId: wiringPluginId,
          itemId: item,
          format: TextFormat.epub,
          bookId: bookId,
          bookTitle: 'Dracula',
        );

    /// Every card state of [bookId] from now on, as types.
    List<CompanionCardState> watchCard(String bookId) {
      final seen = <CompanionCardState>[];
      rig.container.listen(companionCardStateProvider(bookId), (_, next) {
        final v = next.value;
        if (v != null) seen.add(v);
      }, fireImmediately: true);
      return seen;
    }

    Future<void> until(
      List<CompanionCardState> seen,
      bool Function(CompanionCardState) test,
    ) async {
      for (var i = 0; i < 400 && !seen.any(test); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(
        seen.any(test),
        isTrue,
        reason: '${seen.map((e) => e.runtimeType)}',
      );
    }

    test('unknown size: progress, then linked with no state between', () async {
      await rig.launch();
      final bookId = await bookOf('Dracula');
      final bytes = wiringEpub();
      rig.server.files['dracula.epub'] = ServedFile(bytes);
      rig.plugins.textAnswers['g345'] = StartDescriptorFetched(
        textDescriptorToDownload(_sizeless(rig.server.url('dracula.epub'))),
      );
      final seen = watchCard(bookId);
      await until(seen, (s) => s is CardUnlinked);
      final result = await rig.container
          .read(linkTextPortProvider)
          .download(choice(bookId));
      expect(result, isA<LinkTextDone>());
      await until(seen, (s) => s is CardLinked);
      final downloading = seen.whereType<CardDownloading>();
      expect(downloading, isNotEmpty, reason: 'the card showed the download');
      expect(downloading.first.entryId, isNotNull);
      // Unlinked, downloading..., linked: never back to unlinked between.
      final firstDownload = seen.indexWhere((s) => s is CardDownloading);
      expect(
        seen.skip(firstDownload).whereType<CardUnlinked>(),
        isEmpty,
        reason: 'no flicker between the download and the link',
      );
    });

    test('a failure shows Retry, and Retry ends linked', () async {
      await rig.launch();
      final bookId = await bookOf('Dracula');
      // The file is not there yet: the transfer fails.
      rig.plugins.textAnswers['g345'] = StartDescriptorFetched(
        textDescriptorToDownload(_sizeless(rig.server.url('late.epub'))),
      );
      final seen = watchCard(bookId);
      await rig.container.read(linkTextPortProvider).download(choice(bookId));
      await until(seen, (s) => s is CardDownloadFailed);
      final failed = seen.whereType<CardDownloadFailed>().first;
      expect(failed.canRetry, isTrue);
      expect(failed.sentence, isNotEmpty);
      rig.server.files['late.epub'] = ServedFile(wiringEpub());
      await rig.container.read(cardTextDownloadsProvider).retry(failed.entryId);
      await until(seen, (s) => s is CardLinked);
    });

    test('a missing file: Download again restores it', () async {
      await rig.launch();
      final bookId = await bookOf('Dracula');
      final bytes = wiringEpub();
      rig.server.files['dracula.epub'] = ServedFile(bytes);
      rig.plugins.textAnswers['g345'] = StartDescriptorFetched(
        textDescriptorToDownload(_sizeless(rig.server.url('dracula.epub'))),
      );
      final port = rig.container.read(linkTextPortProvider);
      await port.download(choice(bookId));
      await rig.entryIn('Text for Dracula', DownloadEntryState.finished);
      final companion = await rig.container.read(
        companionTextCompositionProvider.future,
      );
      final link = (await companion.service.linkOf(bookId))!;
      // A restored backup: the row is there, the file is not.
      final folder = Directory('${rig.root}/Texts/${link.id}');
      expect(folder.existsSync(), isTrue);
      folder.deleteSync(recursive: true);
      final seen = watchCard(bookId);
      await until(seen, (s) => s is CardFileMissing);
      expect(
        (seen.whereType<CardFileMissing>().first).actionLabel,
        'Download again',
      );
      final cardPort = rig.container.read(companionTextCardPortProvider);
      expect(await cardPort.fixMissingFile(bookId), CardActionResult.done);
      await until(seen, (s) => s is CardDownloading);
      await until(seen, (s) => s is CardLinked);
      final again = (await companion.service.linkOf(bookId))!;
      expect(await companion.service.isFileMissing(again), isFalse);
      expect(again.pluginItemId, 'g345');
    });

    test('Download again when the item is no longer offered', () async {
      await rig.launch();
      final bookId = await bookOf('Dracula');
      rig.server.files['dracula.epub'] = ServedFile(wiringEpub());
      rig.plugins.textAnswers['g345'] = StartDescriptorFetched(
        textDescriptorToDownload(_sizeless(rig.server.url('dracula.epub'))),
      );
      await rig.container.read(linkTextPortProvider).download(choice(bookId));
      await rig.entryIn('Text for Dracula', DownloadEntryState.finished);
      final companion = await rig.container.read(
        companionTextCompositionProvider.future,
      );
      final link = (await companion.service.linkOf(bookId))!;
      Directory('${rig.root}/Texts/${link.id}').deleteSync(recursive: true);
      rig.plugins.textAnswers.remove('g345');
      final cardPort = rig.container.read(companionTextCardPortProvider);
      expect(
        await cardPort.fixMissingFile(bookId),
        CardActionResult.sourceGone,
      );
    });

    test('a second, different text for the same book is refused', () async {
      await rig.launch();
      final bookId = await bookOf('Dracula');
      rig.plugins.textAnswers['g345'] = StartDescriptorFetched(
        textDescriptorToDownload(_sizeless(rig.server.url('slow.epub'))),
      );
      rig.plugins.textAnswers['g999'] = StartDescriptorFetched(
        textDescriptorToDownload(_sizeless(rig.server.url('slow.epub'))),
      );
      final port = rig.container.read(linkTextPortProvider);
      await port.download(choice(bookId));
      final second = await port.download(choice(bookId, item: 'g999'));
      expect(second, isA<LinkTextFailed>());
      final same = await port.download(choice(bookId));
      expect(same, isA<LinkTextDone>(), reason: 'already downloading');
    });
  });
}
