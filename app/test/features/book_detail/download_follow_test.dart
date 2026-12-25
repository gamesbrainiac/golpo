// The plugin book screen follows the live state of its title's download
// (task SRD-344 of add-search-and-downloads; defect of the owner's tablet run
// of 2026-12-25): a cancel made on the Downloads tab reaches the book screen
// that stays mounted in the Search tab's stack. Real shell, router, book
// controller and enqueuer; the queue is the fake Downloads controller.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_providers.dart';
import 'package:golpo/features/downloads/downloads_row.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/book_detail_harness.dart';
import '../../support/downloads_harness.dart';
import '../../support/plugin_ui_harness.dart';

DownloadDescriptor _valid() => DownloadDescriptor(
  files: [
    DownloadFile(
      url: Uri.https('files.example', '/a.mp3'),
      sizeBytes: 1000,
      mimeType: 'audio/mpeg',
    ),
  ],
);

void main() {
  late FakeDownloadSink sink;
  late DownloadItem item;

  Future<void> open(WidgetTester tester) async {
    sink = FakeDownloadSink();
    bookScenario
      ..details = draculaDetails(
        availability: const FreeAvailability(),
        methods: const [AcquireMethod.free],
      )
      ..account = const AcquisitionAccount.none()
      ..downloads = AcquisitionEnqueuer(
        descriptors: FakeDownloadDescriptorPort.returning(_valid()),
        manager: sink,
      );
    bookScenario.extraOverrides.addAll([
      downloadsControllerProvider.overrideWithValue(
        downloadsScenario.controller,
      ),
      downloadsClockProvider.overrideWithValue(downloadsScenario.clock),
    ]);
    await openBookFromSearch(tester);
  }

  Future<void> download(WidgetTester tester) async {
    await tester.tap(find.byKey(pluginBookPrimaryKey));
    await tester.pumpAndSettle();
    // The queue now holds the entry, as the real manager would.
    final pluginId = pluginScenario.plugin('Mock Store').id;
    item = downloadsScenario.item(
      'Dracula',
      pluginId: pluginId,
      itemId: sink.entries.single.itemId,
      state: DownloadEntryState.queued,
    );
    downloadsScenario.controller.set([item]);
    await tester.pumpAndSettle();
  }

  Future<void> goTo(WidgetTester tester, String tab) async {
    await tester.tap(find.text(tab).first);
    await tester.pumpAndSettle();
  }

  void state(DownloadEntryState s, {int percent = 0}) {
    downloadsScenario.controller.set([
      downloadsScenario.item(
        'Dracula',
        pluginId: item.entry.pluginId,
        itemId: item.entry.itemId,
        state: s,
        percent: percent,
      ),
    ]);
  }

  testWidgets('cancel on the Downloads tab brings Download back, and a '
      'second download works', (tester) async {
    await open(tester);
    await download(tester);
    expect(find.text('Added to downloads'), findsOneWidget);
    expect(find.byKey(pluginBookPrimaryKey), findsNothing);

    await goTo(tester, 'Downloads');
    await tester.tap(find.byKey(downloadControlKey(item.id, 'cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(DownloadsText.cancelDownload));
    await tester.pumpAndSettle();
    sink.entries.clear(); // the manager deleted the entry

    await goTo(tester, 'Search');
    expect(find.text('Added to downloads'), findsNothing);
    expect(find.text('Download'), findsOneWidget);

    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();
    expect(sink.entries, hasLength(1));
    expect(find.text('Added to downloads'), findsOneWidget);
  });

  testWidgets('progress, pause and resume follow the entry', (tester) async {
    await open(tester);
    await download(tester);
    state(DownloadEntryState.active, percent: 42);
    await tester.pumpAndSettle();
    expect(find.text('Downloading 42%'), findsOneWidget);
    state(DownloadEntryState.paused, percent: 42);
    await tester.pumpAndSettle();
    expect(find.text('Paused'), findsOneWidget);
    state(DownloadEntryState.active, percent: 50);
    await tester.pumpAndSettle();
    expect(find.text('Downloading 50%'), findsOneWidget);
    state(DownloadEntryState.needsAttention);
    await tester.pumpAndSettle();
    expect(find.text('Needs attention'), findsOneWidget);
    expect(find.byKey(pluginBookPrimaryKey), findsNothing);
  });

  testWidgets('a finished download shows Play', (tester) async {
    await open(tester);
    await download(tester);
    bookScenario.library.sourceIds.add(item.entry.itemId);
    state(DownloadEntryState.finished, percent: 100);
    await tester.pumpAndSettle();
    expect(find.text('Added to downloads'), findsNothing);
    expect(find.text('Play'), findsOneWidget);
  });

  testWidgets('the details cover address goes into the queued entry', (
    tester,
  ) async {
    sink = FakeDownloadSink();
    final base = draculaDetails(
      availability: const FreeAvailability(),
      methods: const [AcquireMethod.free],
    );
    bookScenario
      ..details = PluginBookDetails(
        item: PluginBookItem(
          id: base.item.id,
          title: base.item.title,
          authors: base.item.authors,
          availability: base.item.availability,
          coverUrl: Uri.https('files.example', '/c.jpg'),
        ),
        acquireMethods: base.acquireMethods,
      )
      ..account = const AcquisitionAccount.none()
      ..downloads = AcquisitionEnqueuer(
        descriptors: FakeDownloadDescriptorPort.returning(_valid()),
        manager: sink,
      );
    await openBookFromSearch(tester);
    await tester.tap(find.byKey(pluginBookPrimaryKey));
    await tester.pumpAndSettle();
    expect(
      sink.requests.single.metadataJson,
      contains('https://files.example/c.jpg'),
    );
  });
}
