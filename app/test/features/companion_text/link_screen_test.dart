// The Link a text screen (add-companion-texts task 1.17; spec "Link a text
// screen", "Unlinked texts on this device", "Offline behaviour"): prefilled
// search, format filter, results grouped by plugin, Already on this device,
// the no-plugin and offline states, choosing a result, plain-text safety,
// semantics, 200% text on 320 pt and goldens in dark and light. The port and
// the texts plugins are fakes. Regenerate the goldens from `app/` with:
//   fvm flutter test --update-goldens test/features/companion_text/link_screen_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/link/link_text_port.dart';
import 'package:golpo/features/companion_text/link/link_text_row.dart';
import 'package:golpo/features/companion_text/link/link_text_screen.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show PluginDisabledByUser;
import 'package:material_ui/material_ui.dart';

import '../../support/keyboard_harness.dart';
import '../../support/link_text_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/search_harness.dart';
import '../../theme/font_loader.dart';
import 'fake_link_text_port.dart';

const _gutenberg = 'Project Gutenberg';
const _opentexts = 'Open Texts';

String get _gid => pluginScenario.plugin(_gutenberg).id;
String get _oid => pluginScenario.plugin(_opentexts).id;

TextItem _item(
  String id, {
  String title = 'Dracula',
  List<String> authors = const ['Bram Stoker'],
  Map<TextFormat, int?> formats = const {
    TextFormat.epub: 1100000,
    TextFormat.txt: 860000,
  },
}) => TextItem(
  id: id,
  title: title,
  authors: authors,
  formats: [
    for (final e in formats.entries)
      TextFormatOffer(format: e.key, sizeBytes: e.value),
  ],
);

void _answer(String pluginId, List<TextItem> items) {
  searchScenario.textPort.handlers[pluginId] = (_) async => textPageOf(items);
}

late FakeLinkTextPort _port;
FakeConfirmations get _confirm => linkScenario.confirm;

Future<void> _open(
  WidgetTester tester, {
  LinkTextDevice? device,
  bool dark = true,
  bool narrow = false,
  double height = 640,
}) async => _port = await openLinkScreen(
  tester,
  device: device,
  dark: dark,
  narrow: narrow,
  height: height,
);

Finder get _field => find.byKey(linkTextFieldKey);
Finder _result(String sourceId, String itemId) =>
    find.byKey(linkTextResultKey(sourceId, itemId));

void main() {
  setUpAll(loadGolpoFonts);

  group('the search', () {
    testWidgets('is prefilled with title and author and starts by itself', (
      tester,
    ) async {
      addTextsPlugin(_gutenberg);
      _answer(_gid, [_item('g345')]);
      await _open(tester);
      expect(
        tester.widget<TextField>(_field).controller!.text,
        'Dracula Bram Stoker',
      );
      expect(searchScenario.textPort.calls.map((c) => c.query), [
        'Dracula Bram Stoker',
      ]);
      expect(find.text('Dracula'), findsWidgets);
      expect(_result(_gid, 'g345'), findsOneWidget);
    });

    testWidgets('can be edited and searches again', (tester) async {
      addTextsPlugin(_gutenberg);
      await _open(tester);
      await tester.enterText(_field, 'Carmilla');
      await tester.pump();
      searchScenario.clock.advance(pluginQueryDelay);
      await tester.pumpAndSettle();
      expect(searchScenario.textPort.calls.last.query, 'Carmilla');
    });

    testWidgets('never touches the audiobook plugins', (tester) async {
      addSearchPlugin('Mock Store');
      addTextsPlugin(_gutenberg);
      await _open(tester);
      expect(searchScenario.port.calls, isEmpty);
      expect(find.text('Mock Store'), findsNothing);
    });
  });

  group('the search field', () {
    testWidgets('is not there without a texts plugin, nor for a reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      addSearchPlugin('Mock Store');
      await _open(tester);
      expect(_field, findsNothing);
      expect(find.bySemanticsLabel('Search for a text'), findsNothing);
      expect(find.text('No text source is enabled'), findsOneWidget);
      expect(find.byKey(linkTextChooseFileKey), findsOneWidget);
      expect(find.byKey(linkTextOpenPluginsKey), findsOneWidget);
      handle.dispose();
    });

    testWidgets('is there first, before Choose a file, with a plugin', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      addTextsPlugin(_gutenberg);
      await _open(tester);
      expect(_field, findsOneWidget);
      expect(find.bySemanticsLabel('Search for a text'), findsOneWidget);
      expect(
        tester.getTopLeft(_field).dy,
        lessThan(tester.getTopLeft(find.byKey(linkTextChooseFileKey)).dy),
      );
      handle.dispose();
    });

    testWidgets('does not flash while the plugins load', (tester) async {
      final gate = Completer<void>();
      pluginScenario.host.pluginsGate = gate.future;
      addTextsPlugin(_gutenberg);
      await _open(tester);
      expect(_field, findsNothing);
      expect(find.text('No text source is enabled'), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
      expect(_field, findsOneWidget);
      expect(
        tester.widget<TextField>(_field).controller!.text,
        'Dracula Bram Stoker',
      );
    });

    testWidgets(
      'comes back filled in, and searches, when a plugin is enabled',
      (tester) async {
        await _open(tester);
        expect(_field, findsNothing);
        expect(searchScenario.textPort.calls, isEmpty);
        addTextsPlugin(_gutenberg);
        _answer(_gid, [_item('g345')]);
        pluginScenario.host.announceChange();
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(_field).controller!.text,
          'Dracula Bram Stoker',
        );
        expect(searchScenario.textPort.calls.map((c) => c.query), [
          'Dracula Bram Stoker',
        ]);
        expect(_result(_gid, 'g345'), findsOneWidget);
        expect(find.text('No text source is enabled'), findsNothing);
        expect(find.byKey(linkTextChooseFileKey), findsOneWidget);
      },
    );

    testWidgets('goes when the last plugin is disabled: focus moves to Choose '
        'a file and the keyboard closes', (tester) async {
      addTextsPlugin(_gutenberg);
      await _open(tester);
      useOnScreenKeyboard(tester);
      await tester.tap(_field);
      await tester.pumpAndSettle();
      expect(textFieldFocused, isTrue);
      expect(keyboardIsUp(tester), isTrue);

      pluginScenario.plugin(_gutenberg).state = const PluginDisabledByUser();
      pluginScenario.host.announceChange();
      await tester.pumpAndSettle();

      expect(_field, findsNothing);
      expect(textFieldFocused, isFalse);
      expect(keyboardIsUp(tester), isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
      final button = tester.widget<OutlinedButton>(
        find.byKey(linkTextChooseFileKey),
      );
      expect(button.focusNode!.hasPrimaryFocus, isTrue);
      expect(find.text('No text source is enabled'), findsOneWidget);
    });

    testWidgets('going while it has no focus leaves the focus alone', (
      tester,
    ) async {
      addTextsPlugin(_gutenberg);
      await _open(tester);
      pluginScenario.plugin(_gutenberg).state = const PluginDisabledByUser();
      pluginScenario.host.announceChange();
      await tester.pumpAndSettle();
      expect(_field, findsNothing);
      final button = tester.widget<OutlinedButton>(
        find.byKey(linkTextChooseFileKey),
      );
      expect(button.focusNode!.hasPrimaryFocus, isFalse);
    });
  });

  group('results', () {
    testWidgets('are grouped by plugin in the plugin order', (tester) async {
      addTextsPlugin(_gutenberg);
      addTextsPlugin(_opentexts);
      _answer(_gid, [_item('g1')]);
      _answer(_oid, [_item('o1', title: 'Dracula (annotated)')]);
      await _open(tester);
      // The order of the plugin list (by name): Open Texts, then Gutenberg.
      final g = tester.getTopLeft(find.byKey(searchSectionHeaderKey(_gid)));
      final o = tester.getTopLeft(find.byKey(searchSectionHeaderKey(_oid)));
      expect(o.dy, lessThan(g.dy));
      expect(find.text('$_gutenberg, 1 result'), findsOneWidget);
      expect(_result(_gid, 'g1'), findsOneWidget);
      expect(_result(_oid, 'o1'), findsOneWidget);
    });

    testWidgets('the format filter keeps only that format and its size', (
      tester,
    ) async {
      addTextsPlugin(_gutenberg);
      _answer(_gid, [
        _item('both'),
        _item('txtonly', title: 'Carmilla', formats: {TextFormat.txt: 500000}),
      ]);
      await _open(tester);
      expect(_result(_gid, 'txtonly'), findsOneWidget);
      await tester.tap(
        find.byKey(linkTextFilterChipKey(TextFormatFilter.epub)),
      );
      await tester.pumpAndSettle();
      expect(_result(_gid, 'both'), findsOneWidget);
      expect(_result(_gid, 'txtonly'), findsNothing);
      expect(find.textContaining('EPUB 1.1 MB'), findsOneWidget);
      expect(find.textContaining('TXT 8'), findsNothing);
    });

    testWidgets('a row is one sentence and plain text', (tester) async {
      final handle = tester.ensureSemantics();
      addTextsPlugin(_gutenberg);
      _answer(_gid, [_item('m', title: '<b>Bold</b> https://evil.example')]);
      await _open(tester);
      expect(find.text('<b>Bold</b> https://evil.example'), findsOneWidget);
      expect(
        tester.getSemantics(_result(_gid, 'm')).label,
        '<b>Bold</b> https://evil.example, Bram Stoker, '
        'EPUB 1.1 MB and TXT 860 KB, Free text',
      );
      handle.dispose();
    });

    testWidgets('a text over the limit is disabled with its reason', (
      tester,
    ) async {
      addTextsPlugin(_gutenberg);
      _answer(_gid, [
        _item('big', formats: {TextFormat.epub: 200 * 1024 * 1024}),
      ]);
      await _open(tester);
      expect(find.text('Larger than the 104.9 MB limit'), findsOneWidget);
      await tester.tap(_result(_gid, 'big'));
      await tester.pumpAndSettle();
      expect(_port.downloads, isEmpty);
    });

    testWidgets('one plugin failing leaves the other, and Try again works', (
      tester,
    ) async {
      addTextsPlugin(_gutenberg);
      addTextsPlugin(_opentexts);
      _answer(_oid, [_item('o1')]);
      searchScenario.textPort.handlers[_gid] = (_) async =>
          const TextSearchRefusal(SourceStatus.failed);
      await _open(tester);
      expect(_result(_oid, 'o1'), findsOneWidget);
      expect(find.byKey(searchRetryKey(_gid)), findsOneWidget);
      _answer(_gid, [_item('g1')]);
      await tester.tap(find.byKey(searchRetryKey(_gid)));
      await tester.pumpAndSettle();
      expect(_result(_gid, 'g1'), findsOneWidget);
    });
  });

  group('choosing a result', () {
    testWidgets('starts one download for this book and returns to it', (
      tester,
    ) async {
      addTextsPlugin(_gutenberg);
      _answer(_gid, [_item('g345')]);
      await _open(tester);
      await tester.tap(_result(_gid, 'g345'));
      await tester.pumpAndSettle();
      expect(_port.downloads, hasLength(1));
      final c = _port.downloads.single;
      expect(c.pluginId, _gid);
      expect(c.itemId, 'g345');
      expect(c.format, TextFormat.epub);
      expect(c.offeredSizeBytes, 1100000);
      expect(c.bookTitle, 'Dracula');
      expect(_confirm.asked, isEmpty);
      // Back on the book, not on the Link a text screen.
      expect(find.byKey(linkTextFieldKey), findsNothing);
    });

    testWidgets('the chosen filter picks the format', (tester) async {
      addTextsPlugin(_gutenberg);
      _answer(_gid, [_item('g345')]);
      await _open(tester);
      await tester.tap(find.byKey(linkTextFilterChipKey(TextFormatFilter.txt)));
      await tester.pumpAndSettle();
      await tester.tap(_result(_gid, 'g345'));
      await tester.pumpAndSettle();
      expect(_port.downloads.single.format, TextFormat.txt);
    });

    testWidgets('a double tap starts it once', (tester) async {
      addTextsPlugin(_gutenberg);
      _answer(_gid, [_item('g345')]);
      await _open(tester);
      _port.hold = Completer<void>();
      await tester.tap(_result(_gid, 'g345'));
      await tester.pump();
      await tester.tap(_result(_gid, 'g345'));
      await tester.pump();
      _port.hold!.complete();
      await tester.pumpAndSettle();
      expect(_port.downloads, hasLength(1));
    });

    testWidgets('a failure stays on the screen with its words', (tester) async {
      addTextsPlugin(_gutenberg);
      _answer(_gid, [_item('g345')]);
      await _open(tester);
      _port.downloadResult = const LinkTextFailed('Could not reach it.');
      await tester.tap(_result(_gid, 'g345'));
      await tester.pumpAndSettle();
      expect(find.text('Could not link: Could not reach it.'), findsOneWidget);
      expect(find.byKey(linkTextFieldKey), findsOneWidget);
    });

    testWidgets('a book that has a text asks first; no keeps everything', (
      tester,
    ) async {
      addTextsPlugin(_gutenberg);
      _answer(_gid, [_item('g345')]);
      await _open(
        tester,
        device: LinkTextDevice(current: storedText('old', bookId: 'b')),
      );
      _confirm.answer = false;
      await tester.tap(_result(_gid, 'g345'));
      await tester.pumpAndSettle();
      expect(_confirm.asked, ['Dracula -> Dracula']);
      expect(_port.downloads, isEmpty);
      _confirm.answer = true;
      await tester.tap(_result(_gid, 'g345'));
      await tester.pumpAndSettle();
      expect(_port.downloads, hasLength(1));
    });
  });

  group('already on this device', () {
    testWidgets('an unlinked text links in one tap without a download', (
      tester,
    ) async {
      addTextsPlugin(_gutenberg);
      _answer(_gid, [_item('g345')]);
      await _open(
        tester,
        device: LinkTextDevice(
          unlinked: [
            storedText(
              't1',
              pluginId: _gid,
              itemId: 'g345',
              authors: 'Bram Stoker',
            ),
          ],
        ),
      );
      expect(find.text('Already on this device'), findsOneWidget);
      // The same text is not offered a second time for download.
      expect(_result(_gid, 'g345'), findsNothing);
      await tester.tap(find.byKey(linkTextDeviceKey('t1')));
      await tester.pumpAndSettle();
      expect(_port.linked, ['t1:false']);
      expect(_port.downloads, isEmpty);
    });

    testWidgets('a file text shows where it came from', (tester) async {
      addTextsPlugin(_gutenberg);
      await _open(
        tester,
        device: LinkTextDevice(unlinked: [storedText('f1', title: 'Emma')]),
      );
      expect(find.text('Emma'), findsOneWidget);
      expect(find.textContaining('Added from this device'), findsOneWidget);
    });

    testWidgets('replacing asks first and links with replace', (tester) async {
      addTextsPlugin(_gutenberg);
      await _open(
        tester,
        device: LinkTextDevice(
          unlinked: [storedText('t1')],
          current: storedText('old', bookId: 'b', title: 'Old text'),
        ),
      );
      await tester.tap(find.byKey(linkTextDeviceKey('t1')));
      await tester.pumpAndSettle();
      expect(_confirm.asked, ['Old text -> Dracula']);
      expect(_port.linked, ['t1:true']);
    });
  });

  group('without a texts plugin', () {
    testWidgets('explains, links to Plugins and still offers Choose a file', (
      tester,
    ) async {
      addSearchPlugin('Mock Store');
      await _open(tester);
      expect(find.text('No text source is enabled'), findsOneWidget);
      expect(find.byKey(linkTextOpenPluginsKey), findsOneWidget);
      expect(find.byKey(linkTextChooseFileKey), findsOneWidget);
      expect(searchScenario.textPort.calls, isEmpty);
      await tester.tap(find.byKey(linkTextChooseFileKey));
      await tester.pumpAndSettle();
      expect(_port.chooseFileCalls, 1);
    });

    testWidgets('the Plugins button opens Settings, Plugins', (tester) async {
      await _open(tester);
      await tester.tap(find.byKey(linkTextOpenPluginsKey));
      await tester.pumpAndSettle();
      expect(find.byKey(linkTextFieldKey), findsNothing);
    });

    testWidgets('the unlinked texts are still listed', (tester) async {
      await _open(
        tester,
        device: LinkTextDevice(unlinked: [storedText('f1', title: 'Emma')]),
      );
      expect(find.text('Emma'), findsOneWidget);
    });
  });

  group('offline', () {
    testWidgets('plugin sections say Offline, the device section works', (
      tester,
    ) async {
      searchScenario.connectivity.isOnline = false;
      addTextsPlugin(_gutenberg);
      await _open(
        tester,
        device: LinkTextDevice(unlinked: [storedText('f1', title: 'Emma')]),
      );
      expect(find.byKey(linkTextOfflineKey), findsOneWidget);
      expect(find.text('Offline'), findsWidgets);
      expect(searchScenario.textPort.calls, isEmpty);
      await tester.tap(find.byKey(linkTextDeviceKey('f1')));
      await tester.pumpAndSettle();
      expect(_port.linked, ['f1:false']);
    });
  });

  group('accessibility', () {
    testWidgets('headings, the filter group and 44 pt targets', (tester) async {
      final handle = tester.ensureSemantics();
      addTextsPlugin(_gutenberg);
      _answer(_gid, [_item('g345')]);
      await _open(
        tester,
        device: LinkTextDevice(unlinked: [storedText('f1', title: 'Emma')]),
      );
      final heading = tester.getSemantics(find.text('Already on this device'));
      expect(heading.getSemanticsData().flagsCollection.isHeader, isTrue);
      final group = tester.getSemantics(find.byKey(linkTextFilterKey));
      expect(group.label, 'Format filter');
      expect(group.value, 'All selected');
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      handle.dispose();
    });
  });

  for (final (theme, dark) in [('dark', true), ('light', false)]) {
    group('200% text on 320 pt, $theme theme', () {
      testWidgets('results', tags: ['golden'], (tester) async {
        addTextsPlugin(_gutenberg);
        _answer(_gid, [
          _item(
            'g345',
            title: 'Dracula; or, The Un-Dead: the complete annotated edition',
            authors: ['Bram Stoker', 'Another Very Long Editor Name'],
          ),
          _item('g2', title: 'Carmilla', authors: ['Sheridan Le Fanu']),
        ]);
        await _open(
          tester,
          dark: dark,
          narrow: true,
          height: 1500,
          device: LinkTextDevice(
            unlinked: [storedText('f1', title: 'Emma', authors: 'Jane Austen')],
          ),
        );
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byType(MaterialApp).first,
          matchesGoldenFile('goldens/link_results_$theme.png'),
        );
      });

      testWidgets('no texts plugin', tags: ['golden'], (tester) async {
        await _open(tester, dark: dark, narrow: true, height: 1000);
        expect(tester.takeException(), isNull);
        expect(find.byKey(linkTextOpenPluginsKey), findsOneWidget);
        await expectLater(
          find.byType(MaterialApp).first,
          matchesGoldenFile('goldens/link_no_plugin_$theme.png'),
        );
      });
    });
  }
}
