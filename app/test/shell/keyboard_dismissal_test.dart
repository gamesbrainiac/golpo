// Leaving the on-screen keyboard on iPhone and iPad (SRD-420): the one rule at
// the root of the app (`KeyboardDismissal`) on every surface that has a text
// field, what it leaves to Flutter, and that Android is unchanged. The Search
// tab's own cases are in test/features/search/leave_keyboard_test.dart.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/link/link_text_screen.dart';
import 'package:golpo/features/library/edit/edit_item_screen.dart';
import 'package:golpo/features/library/organize/move_sheet.dart';
import 'package:golpo/features/library/organize/new_folder_dialog.dart';
import 'package:golpo/features/library/organize/organize_text.dart';
import 'package:golpo/features/library/selection/bulk_actions.dart';
import 'package:golpo/features/library/selection/selection_bar.dart';
import 'package:golpo/features/library/widgets/library_search_field.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/features/player/bookmark_note_dialog.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';
import 'package:golpo/features/player/playback_settings_screen.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';
import 'package:golpo/features/player/sleep_timer_sheet.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_secret_row.dart';
import 'package:golpo/features/plugins/detail/plugin_settings_section.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_pickers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show InMemorySecureKeyValueStore;
import 'package:material_ui/material_ui.dart';

import '../support/ai_server_harness.dart';
import '../support/bookmark_harness.dart';
import '../support/device_fixtures.dart';
import '../support/drag_harness.dart' show openMoveSheet;
import '../support/keyboard_harness.dart';
import '../support/library_checks.dart';
import '../support/library_harness.dart';
import '../support/link_text_harness.dart';
import '../support/player_ui_harness.dart';
import '../support/plugin_ui_harness.dart';
import '../support/recap_harness.dart';
import '../support/search_harness.dart';
import '../support/secret_settings_harness.dart';
import '../support/selection_checks.dart';
import '../support/shell_harness.dart';
import '../support/sleep_timer_harness.dart';

final _iphone = TargetPlatformVariant.only(TargetPlatform.iOS);
final _android = TargetPlatformVariant.only(TargetPlatform.android);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// A surface with a text field: how to get there and the field.
class _Surface {
  const _Surface(this.name, this.file, this.field, this.open);

  final String name;

  /// The source file that builds the field.
  final String file;
  final Key field;
  final Future<void> Function(WidgetTester tester) open;
}

final _surfaces = [
  _Surface(
    'library search',
    'features/library/widgets/library_search_field.dart',
    librarySearchFieldKey,
    (tester) async {
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      await _tap(tester, find.byKey(librarySearchButtonKey));
    },
  ),
  _Surface(
    'link a text',
    'features/companion_text/link/link_text_screen.dart',
    linkTextFieldKey,
    (tester) async {
      // The field is there while a plugin offers texts.
      addTextsPlugin('Project Gutenberg');
      await openLinkScreen(tester);
    },
  ),
  _Surface(
    'edit a book',
    'features/library/edit/edit_item_screen.dart',
    editTitleKey,
    (tester) async {
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      await _tap(tester, find.byTooltip('Actions for Dune'));
      await _tap(tester, find.byKey(rowEditKey));
    },
  ),
  _Surface(
    'bind books',
    'features/library/selection/bulk_actions.dart',
    bindTitleFieldKey,
    (tester) async {
      await testLibrary.addLinkedBook('Part 1');
      await testLibrary.addLinkedBook('Part 2');
      await pumpGolpoApp(tester);
      await longPressRow(tester, 'Part 1');
      await _tap(tester, bookRowFinder('Part 2'));
      await _tap(tester, find.byKey(selectionBindKey));
    },
  ),
  const _Surface(
    'new folder',
    'features/library/organize/new_folder_dialog.dart',
    newFolderNameKey,
    _openNewFolder,
  ),
  const _Surface(
    'bookmark note',
    'features/player/bookmark_note_dialog.dart',
    bookmarkNoteFieldKey,
    _openBookmarkNote,
  ),
  _Surface(
    'playback settings',
    'features/player/playback_settings_screen.dart',
    sleepAutoDurationFieldKey,
    (tester) async {
      await openPlaybackSettings(tester);
      await _tap(tester, find.byKey(sleepAutoSwitchKey));
      await _tap(tester, find.byKey(sleepAutoDurationRowKey));
    },
  ),
  _Surface(
    'sleep timer',
    'features/player/sleep_timer_sheet.dart',
    sleepCustomFieldKey,
    (tester) async {
      await pumpGolpoApp(tester);
      await ensureBookLoaded(tester);
      await openSleepSheet(tester);
    },
  ),
  _Surface(
    'a name in the Recap tab',
    'features/player/recap/recap_tab.dart',
    recapNameKey,
    (tester) async {
      await openRecapPlayer(tester);
      await openRecapTab(tester);
      await tapRecap(tester, recapSomeoneMissingKey);
    },
  ),
  _Surface(
    'plugin settings',
    'features/plugins/detail/plugin_settings_section.dart',
    settingsEditorFieldKey,
    (tester) async {
      final plugin = pluginScenario.plugin('Mock Store')
        ..settings = [
          SettingField(
            key: 'nick',
            label: 'Nick',
            type: SettingType.string,
            defaultValue: '',
          ),
        ];
      await openPluginScreen(tester, detailLocationOf(plugin.name));
      await tester.dragUntilVisible(
        find.byKey(settingControlKey('nick')),
        find.byKey(detailListKey),
        const Offset(0, -200),
      );
      await _tap(tester, find.byKey(settingControlKey('nick')));
    },
  ),
  _Surface(
    'plugin key',
    'features/plugins/detail/plugin_secret_row.dart',
    secretFieldKey,
    (tester) async {
      declareSecretSettings('LibriVox', 'a', 'First key', 'b', 'Second key');
      await openSecretSheet(tester, 'First key');
    },
  ),
  _Surface(
    'add a plugin',
    'features/plugins/add/install_source_controls.dart',
    installUrlFieldKey,
    (tester) async {
      await openPluginScreen(tester, addPluginLocation);
      await tester.scrollUntilVisible(
        find.byKey(installUrlFieldKey),
        200,
        scrollable: find.byType(Scrollable).first,
      );
    },
  ),
  const _Surface(
    'address of the AI server',
    'features/settings/ai_server/ai_server_screen.dart',
    aiServerAddressKey,
    _openAiServer,
  ),
  const _Surface(
    'token of the AI server',
    'features/settings/ai_server/ai_server_screen.dart',
    aiServerTokenKey,
    _openAiServer,
  ),
  _Surface(
    'model of the AI server',
    'features/settings/ai_server/ai_server_pickers.dart',
    aiModelFieldKey,
    (tester) async {
      await _openAiServer(tester, address: homeAddress);
      await _tap(tester, find.byKey(aiServerModelKey));
    },
  ),
  _Surface(
    'name of an AI source',
    'features/settings/ai_server/ai_server_pickers.dart',
    aiSourceNameFieldKey,
    (tester) async {
      await _openAiServer(
        tester,
        address: homeAddress,
        location: aiSourceLocation(firstAiSourceId),
      );
      await _tap(tester, find.byKey(aiSourceNameRowKey));
    },
  ),
];

Future<void> _openAiServer(
  WidgetTester tester, {
  String? address,
  String location = aiServerLocation,
}) async {
  final store = InMemorySecureKeyValueStore();
  if (address != null) {
    await seedAiServer(store, address: address, model: null);
    // Without the record it would be what an earlier install left behind.
    await testLibrary.ready;
    await AiServerRecord(DriftSettingsStore(testLibrary.db)).markKept();
  }
  await pumpGolpoApp(
    tester,
    location: location,
    overrides: [aiServerSecureStoreProvider.overrideWithValue(store)],
  );
}

Future<void> _openNewFolder(WidgetTester tester) async {
  await testLibrary.addBook('Dune');
  await pumpGolpoApp(tester);
  await openMoveSheet(tester, 'Dune');
  await _tap(tester, find.byKey(moveNewFolderKey));
}

Future<void> _openBookmarkNote(WidgetTester tester) async {
  await pumpGolpoApp(tester);
  final service = await loadBookWithoutBookmarks(tester);
  final mark = await addBookmark(tester, service, const Duration(seconds: 10));
  await openBookmarkSheet(tester);
  await _tap(tester, find.byKey(bookmarkEditKey(mark.id)));
}

/// Opens [surface] and puts the cursor in its field, with the keyboard up.
Future<void> _edit(WidgetTester tester, _Surface surface) async {
  await surface.open(tester);
  useOnScreenKeyboard(tester);
  await _tap(tester, find.byKey(surface.field));
  expect(textFieldFocused, isTrue);
  expect(keyboardIsUp(tester), isTrue);
}

/// A point of the surface outside the field that no control reacts to: the
/// words of a heading, or the gap just above the field.
Offset _outside(WidgetTester tester, _Surface surface) {
  final field = tester.getRect(find.byKey(surface.field));
  return Offset(field.left + 2, field.top - 3);
}

/// The gap between the two fields of the edit screen: part of its list, and
/// no control.
Offset _gapInEdit(WidgetTester tester) {
  final title = tester.getRect(find.byKey(editTitleKey));
  final author = tester.getRect(find.byKey(editAuthorKey));
  return Offset(title.center.dx, (title.bottom + author.top) / 2);
}

void main() {
  test('every text field of the app is on the list of this test', () {
    final fields = RegExp(r'\b(TextField|TextFormField|EditableText)\(');
    final files = {
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart'))
          if (fields.hasMatch(f.readAsStringSync()))
            f.path.replaceAll(r'\', '/').substring('lib/'.length),
    };
    expect(files, {
      'features/search/search_screen.dart',
      'features/plugins/add/install_source_controls.dart',
      for (final s in _surfaces) s.file,
    });
  });

  for (final surface in _surfaces) {
    testWidgets(
      '${surface.name}: a touch outside closes the keyboard and '
      'nothing else',
      variant: _iphone,
      (tester) async {
        await _edit(tester, surface);
        final text = tester
            .widget<TextField>(find.byKey(surface.field))
            .controller!
            .text;

        await tester.tapAt(_outside(tester, surface));
        await tester.pumpAndSettle();

        expect(textFieldFocused, isFalse);
        expect(keyboardIsUp(tester), isFalse);
        expect(tester.testTextInput.isVisible, isFalse);
        final field = tester.widget<TextField>(find.byKey(surface.field));
        expect(field.controller!.text, text);

        // And it can be used again.
        await _tap(tester, find.byKey(surface.field));
        expect(keyboardIsUp(tester), isTrue);
      },
    );
  }

  group('the first touch acts', () {
    testWidgets('Save in a dialog', variant: _iphone, (tester) async {
      await _openBookmarkNote(tester);
      useOnScreenKeyboard(tester);
      await _tap(tester, find.byKey(bookmarkNoteFieldKey));
      await tester.enterText(find.byKey(bookmarkNoteFieldKey), 'A note');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(bookmarkNoteSaveKey));
      await tester.pumpAndSettle();
      expect(find.byKey(bookmarkNoteFieldKey), findsNothing);
      expect((await storedBookmarks(tester)).single.note, 'A note');
      expect(keyboardIsUp(tester), isFalse);
    });

    testWidgets('Cancel in a dialog', variant: _iphone, (tester) async {
      await _openBookmarkNote(tester);
      useOnScreenKeyboard(tester);
      await _tap(tester, find.byKey(bookmarkNoteFieldKey));
      await tester.tap(find.byKey(bookmarkNoteCancelKey));
      await tester.pumpAndSettle();
      expect(find.byKey(bookmarkNoteFieldKey), findsNothing);
      expect(keyboardIsUp(tester), isFalse);
    });

    testWidgets('Done on the keyboard in the new folder dialog', (
      tester,
    ) async {
      await _openNewFolder(tester);
      useOnScreenKeyboard(tester);
      await _tap(tester, find.byKey(newFolderNameKey));
      expect(keyboardIsUp(tester), isTrue);

      // Without a name the keyboard goes and the dialog says what is missing.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(keyboardIsUp(tester), isFalse);
      expect(find.text(newFolderEmptyText), findsOneWidget);

      await _tap(tester, find.byKey(newFolderNameKey));
      await tester.enterText(find.byKey(newFolderNameKey), 'Holiday');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byKey(newFolderDialogKey), findsNothing);
      expect(keyboardIsUp(tester), isFalse);
      expect(folderRowFinder('Holiday'), findsOneWidget);
    }, variant: _iphone);

    testWidgets('another field takes the focus and the keyboard never goes', (
      tester,
    ) async {
      await _edit(tester, _surfaces.firstWhere((s) => s.name == 'edit a book'));
      tester.testTextInput.log.clear();
      await tester.tap(find.byKey(editAuthorKey));
      await tester.pumpAndSettle();
      final author = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(editAuthorKey),
          matching: find.byType(EditableText),
        ),
      );
      expect(author.focusNode.hasFocus, isTrue);
      expect(keyboardIsUp(tester), isTrue);
      expect(
        tester.testTextInput.log.map((c) => c.method),
        isNot(contains('TextInput.hide')),
      );
    }, variant: _iphone);
  });

  group('dragging', () {
    testWidgets('the content closes it while the finger is still down', (
      tester,
    ) async {
      device.sizeOverride = const Size(390, 720);
      await _edit(tester, _surfaces.firstWhere((s) => s.name == 'edit a book'));
      final finger = await tester.startGesture(_gapInEdit(tester));
      for (var i = 0; i < 4; i++) {
        await finger.moveBy(const Offset(0, -20));
        await tester.pump();
      }
      expect(textFieldFocused, isFalse);
      await finger.up();
      await tester.pumpAndSettle();
    }, variant: _iphone);

    testWidgets('the text inside the field keeps it', variant: _iphone, (
      tester,
    ) async {
      await _openBookmarkNote(tester);
      useOnScreenKeyboard(tester);
      await _tap(tester, find.byKey(bookmarkNoteFieldKey));
      await tester.enterText(
        find.byKey(bookmarkNoteFieldKey),
        List.filled(12, 'line').join('\n'),
      );
      await tester.pumpAndSettle();
      final field = find.byKey(bookmarkNoteFieldKey);
      final inside = tester
          .state<ScrollableState>(
            find.descendant(of: field, matching: find.byType(Scrollable)),
          )
          .position;
      final before = inside.pixels;
      await tester.drag(field, const Offset(0, 40));
      await tester.pumpAndSettle();
      expect(inside.pixels, isNot(before), reason: 'the text scrolled');
      expect(textFieldFocused, isTrue);
    });
  });

  group('left to Flutter', () {
    final edit = _surfaces.firstWhere((s) => s.name == 'edit a book');

    testWidgets('with a hardware keyboard a touch keeps the focus', (
      tester,
    ) async {
      useDevice(tester, tablet);
      await edit.open(tester);
      await _tap(tester, find.byKey(edit.field));
      expect(keyboardIsUp(tester), isFalse);
      await tester.tapAt(_outside(tester, edit));
      await tester.pumpAndSettle();
      expect(textFieldFocused, isTrue);
    }, variant: _iphone);

    testWidgets('a mouse click leaves the field, as before', (tester) async {
      useDevice(tester, tablet);
      await edit.open(tester);
      await _tap(tester, find.byKey(edit.field));
      await tester.tapAt(_outside(tester, edit), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(textFieldFocused, isFalse);
    }, variant: _iphone);

    testWidgets('on Android a touch and a drag keep the keyboard', (
      tester,
    ) async {
      device.sizeOverride = const Size(390, 720);
      await _edit(tester, edit);
      await tester.tapAt(_gapInEdit(tester));
      await tester.pumpAndSettle();
      expect(keyboardIsUp(tester), isTrue);
      await tester.dragFrom(_gapInEdit(tester), const Offset(0, -80));
      await tester.pumpAndSettle();
      expect(textFieldFocused, isTrue);
      expect(keyboardIsUp(tester), isTrue);
    }, variant: _android);
  });
}
