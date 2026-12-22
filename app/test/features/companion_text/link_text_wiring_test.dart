// Choosing a text result on the app's real compositions (task 1.17 of
// add-companion-texts): the Link a text port starts a `text` download for the
// book through the real download manager, the descriptor has no size (like
// Project Gutenberg's), and the entry ends linked. The plugin side is
// scripted; everything else is real.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/companion_text/link/link_text_port.dart';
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
}
