// The steps of "Details of a removed plugin" (MET-304): a real in-memory
// library with details a plugin filled, the plugin's detail screen and its
// remove question with the switch for those details.
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_remove_dialog.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart' show SwitchListTile;

import 'library_harness.dart';
import 'plugin_ui_harness.dart';
import 'shell_harness.dart';
import 'test_file_system.dart';

const _name = 'Mock Store';
const _pluginId = 'mock-store';
const _plugin = DetailSource.plugin(_pluginId);

/// The books the plugin filled, by title, and their cover files.
final List<String> _titles = [];
String? _userBook;

/// Fills [count] books with details of the plugin, a cover file each; the
/// first also has a publisher of the user and a language from the file.
Future<void> seedPluginDetails(int count) async {
  final lib = testLibrary;
  final fs = testFileSystem;
  _titles.clear();
  for (var i = 1; i <= count; i++) {
    final title = 'Book $i';
    final book = await lib.addBook(title);
    final cover = 'Covers/${book.id}.jpg';
    fs.addFiles(['$testStorageRoot/$cover']);
    if (i == 1) {
      _userBook = book.id;
      await lib.repository.updateBookDetails(
        book.id,
        publisher: const FieldChange('Mine'),
      );
      await lib.repository.fillMissingDetails(
        book.id,
        details: const BookDetailValues(language: 'bn'),
        source: const DetailSource.file(),
      );
    }
    await lib.repository.fillMissingDetails(
      book.id,
      author: 'Plugin Author $i',
      coverPath: cover,
      details: const BookDetailValues(
        narrators: ['Plugin Narrator'],
        publisher: 'Plugin Publisher',
      ),
      source: _plugin,
    );
    _titles.add(title);
  }
}

/// Opens the remove question of the plugin, with the switch [on] or off, and
/// confirms it.
Future<void> _removeWithSwitch(WidgetTester tester, {required bool on}) async {
  final s = pluginScenario;
  s.plugin(_name);
  s.host.removeResult = Removed(
    _pluginId,
    RemoveReport(signOut: RemoteSignOut.notNeeded, steps: const []),
  );
  await pumpGolpoApp(
    tester,
    location: detailLocationOf(_name),
    overrides: s.overrides(),
  );
  await tester.dragUntilVisible(
    find.byKey(detailRemoveKey),
    find.byKey(detailListKey),
    const Offset(0, -200),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(detailRemoveKey));
  await tester.pumpAndSettle();
  expect(find.byKey(removeDetailsSwitchKey), findsOneWidget);
  expect(
    find.text('Also remove the details it added to ${_titles.length} books'),
    findsOneWidget,
  );
  expect(
    tester.widget<SwitchListTile>(find.byKey(removeDetailsSwitchKey)).value,
    isFalse,
    reason: 'off by default',
  );
  if (on) {
    await tester.tap(find.byKey(removeDetailsSwitchKey));
    await tester.pumpAndSettle();
  }
  await tester.pump(removeConfirmArmDelay + const Duration(milliseconds: 50));
  await tester.tap(find.byKey(removeConfirmKey));
  await tester.pumpAndSettle();
}

Future<void> removePluginWithDetailsSwitchOff(WidgetTester tester) async {
  await seedPluginDetails(2);
  await _removeWithSwitch(tester, on: false);
}

Future<void> removePluginWithDetailsSwitchOn(
  WidgetTester tester,
  int books,
) async {
  await seedPluginDetails(books);
  await _removeWithSwitch(tester, on: true);
}

Future<Map<String, BookMetadata?>> _metadata() async => {
  for (final title in _titles)
    title: await testLibrary.repository.getMetadata(
      testLibrary.bookIds[title]!,
    ),
};

Future<void> expectPluginDetailsKept() async {
  final lib = testLibrary;
  for (final entry in (await _metadata()).entries) {
    final m = entry.value!;
    expect(m.author.value, startsWith('Plugin Author'), reason: entry.key);
    expect(m.narrators.value, ['Plugin Narrator']);
    expect(m.cover.value, isNotNull);
    final file = '$testStorageRoot/${m.cover.value}';
    expect(testFileSystem.files, contains(file));
  }
  expect(lib.bookIds, hasLength(_titles.length));
}

Future<void> expectPluginDetailsGone(int books) async {
  expect(_titles, hasLength(books));
  for (final entry in (await _metadata()).entries) {
    final m = entry.value!;
    expect(m.author.value, isNull, reason: entry.key);
    expect(m.cover.value, isNull);
    expect(m.narrators.value, isNull);
    expect(m.isCleared(MissingDetail.author), isFalse);
    expect(
      testFileSystem.files.where((f) => f.contains('Covers/')),
      isEmpty,
      reason: 'unused cover files are deleted',
    );
  }
  final first = (await testLibrary.repository.getMetadata(_userBook!))!;
  expect(first.publisher.value, 'Mine');
  expect(first.publisher.source?.origin, DetailOrigin.user);
  expect(first.language.value, 'bn');
  expect(first.language.source?.origin, DetailOrigin.file);
}

extension on BookMetadata {
  bool isCleared(MissingDetail field) => this[field].isCleared;
}
