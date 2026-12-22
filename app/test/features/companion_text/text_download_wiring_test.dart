// A text download through the app's download pipeline ends linked to its
// book (task 1.28 of add-companion-texts): the downloads composition hands
// `text` entries to the companion text service of the same scope.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/companion_text_wiring_rig.dart' show wiringEpub;
import '../../support/downloads_wiring_rig.dart';

void main() {
  late WiringRig rig;

  setUp(() async {
    rig = await WiringRig.start();
    addTearDown(() => rig.close());
  });

  test('a finished text download is linked to its target book', () async {
    await rig.launch();
    final repository = await rig.container.read(
      libraryRepositoryProvider.future,
    );
    final book = await repository.createBook(const NewBook(title: 'Dracula'));
    final bytes = wiringEpub();
    final descriptor = rig.offer(
      'dracula-text',
      'dracula.epub',
      bytes,
      sha256: await rig.sha256Of(bytes),
    );

    await rig.composition.manager.enqueue(
      DownloadRequest(
        pluginId: wiringPluginId,
        itemId: 'dracula-text',
        title: 'Text for Dracula',
        descriptor: descriptor,
        kind: DownloadKind.text,
        targetBookId: book.id,
      ),
    );
    await rig.entryIn('Text for Dracula', DownloadEntryState.finished);

    final companion = await rig.container.read(
      companionTextCompositionProvider.future,
    );
    final link = await companion.service.linkOf(book.id);
    expect(link, isNotNull);
    expect(link!.sourceKind, TextSourceKind.plugin);
    expect(link.pluginId, wiringPluginId);
    expect(link.pluginItemId, 'dracula-text');
    expect(rig.stagedFilesLeft(), isEmpty);
    expect(await rig.libraryBooks(), hasLength(1), reason: 'no new book');
  });
}
