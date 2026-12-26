// Rows, covers, the continue card, search results, Downloads and the mini
// player at the device's own font and the device's own text scaling (LIB-321).
//
// The rest of the suite draws the stand-in test font and scales it linearly,
// which hides rows that are sized from `textScaler.scale(rowHeight)`; this
// file draws Inter and Sora and scales like Android 14 (`AndroidTextScaler`),
// in four windows, at 1.0, 1.3 and 2.0, light and dark. Goldens at 2.0 live
// in `goldens/`. Regenerate them from `app/` with:
//   fvm flutter test --update-goldens test/features/library/large_text_real_fonts_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_list.dart';
import 'package:golpo/features/library/widgets/library_search_field.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/downloads_harness.dart';
import '../../support/library_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/real_font_harness.dart';
import '../../support/selection_checks.dart';
import '../../support/shell_harness.dart';

const _themes = [('dark', Brightness.dark), ('light', Brightness.light)];

/// A title of ordinary length: 24 characters, at least 20 of which must show
/// where the window has the room.
const _longTitle = 'Pleasant Grove Chronicle';
const _longAuthor = 'William Browne';

/// Windows wide enough for a row with 20 characters of title at any scale.
bool _roomy(Size size) => size.width >= 800 && size.height >= 800;

///

/// The cover tiles on screen show their initials whole.
List<String> _clippedInitials(WidgetTester tester) {
  final bad = <String>[];
  for (final tile
      in find.byKey(const ValueKey('book-cover-fallback')).evaluate()) {
    final text = find.descendant(
      of: find.byWidget(tile.widget),
      matching: find.byType(Text),
    );
    final paragraph = tester.renderObject<RenderParagraph>(text.first);
    final box = tester.getSize(find.byWidget(tile.widget));
    final shown = paragraph.text.toPlainText();
    final wide = paragraph
        .getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: shown.length),
        )
        .fold<double>(0, (w, b) => w + b.toRect().width);
    if (paragraph.didExceedMaxLines ||
        wide > box.width - 4 ||
        paragraph.size.height > box.height) {
      bad.add('"$shown" ${wide.toStringAsFixed(1)} in ${box.width}');
    }
  }
  return bad;
}

/// Whether the title [text] shows whole (not cut to an ellipsis).
bool _shownWhole(WidgetTester tester, String text) {
  final finder = find.text(text);
  if (finder.evaluate().isEmpty) return false;
  return !tester.renderObject<RenderParagraph>(finder.first).didExceedMaxLines;
}

Future<void> _expectFits(
  WidgetTester tester,
  List<String> problems,
  String name, {
  String? wholeTitle,
  Size? size,
}) async {
  await tester.pump();
  for (final bad in _clippedInitials(tester)) {
    problems.add('$name: clipped initials $bad');
  }
  if (wholeTitle != null && size != null && _roomy(size)) {
    if (!_shownWhole(tester, wholeTitle)) {
      problems.add(
        '$name: "$wholeTitle" is cut off at ${size.width}x${size.height}',
      );
    }
  }
}

Future<void> _seed() async {
  final folder = await testLibrary.addFolder('Sci-fi');
  await testLibrary.addBook(_longTitle, author: _longAuthor, percent: 32);
  await testLibrary.addBook('Variable Star', author: 'Philip K. Dick');
  await testLibrary.addBook('Walden', finished: true);
  await testLibrary.repository.createBook(
    const NewBook(
      title: 'Gone Missing',
      files: [NewBookFile(relativePath: 'gone.mp3', durationMs: 3600000)],
    ),
  );
  await testLibrary.addBook(
    'Dune',
    author: 'Frank Herbert',
    parentId: folder.id,
  );
}

Future<void> _open(
  WidgetTester tester,
  Size size,
  double scale,
  Brightness brightness, {
  String? location,
}) async {
  useRealFontWindow(tester, size, scale, brightness);
  await pumpGolpoApp(tester, location: location ?? '/library');
}

/// A test whose problems (framework errors such as an overflow, a clipped
/// initial, a cut-off title) are all collected and listed together.
void _case(
  String name,
  Future<void> Function(WidgetTester tester, List<String> problems) body,
) => testWidgets(name, (tester) async {
  await expectNoFrameworkErrors((problems) => body(tester, problems));
});

void main() {
  setUpAll(useRealFonts);

  for (final (themeName, brightness) in _themes) {
    for (final scale in realFontScales) {
      for (final (windowName, size) in realFontWindows) {
        group('$themeName, text $scale, $windowName', () {
          _case('the library list', (tester, errors) async {
            await _seed();
            await _open(tester, size, scale, brightness);
            await _expectFits(
              tester,
              errors,
              'library list',
              // At the default size the columns are as designed; with large
              // text a title keeps room (task LIB-321).
              wholeTitle: scale > 1 ? _longTitle : null,
              size: size,
            );
          });

          _case('folder rows in a folder', (tester, errors) async {
            await _seed();
            final folder = testLibrary.folders['Sci-fi']!;
            await testLibrary.addFolder('Inner', parentId: folder.id);
            await _open(
              tester,
              size,
              scale,
              brightness,
              location: libraryFolderLocation(folder.id),
            );
            await _expectFits(tester, errors, 'folder');
          });

          _case('selection mode', (tester, errors) async {
            await _seed();
            await _open(tester, size, scale, brightness);
            await longPressRow(tester, _longTitle);
            await _expectFits(tester, errors, 'selection mode');
          });

          _case('search results', (tester, errors) async {
            await _seed();
            await _open(tester, size, scale, brightness);
            await tester.tap(find.byKey(librarySearchButtonKey));
            await tester.pumpAndSettle();
            await tester.enterText(find.byKey(librarySearchFieldKey), 'u');
            await tester.pumpAndSettle();
            await _expectFits(tester, errors, 'search results');
          });

          _case('the continue card and the mini player', (
            tester,
            errors,
          ) async {
            playerScenario.title = _longTitle;
            playerScenario.author = _longAuthor;
            useRealFontWindow(tester, size, scale, brightness);
            await pumpGolpoApp(tester);
            await ensureBookLoaded(tester);
            expect(find.byKey(miniPlayerKey), findsOneWidget);
            await _expectFits(tester, errors, 'continue card and mini player');
          });

          _case('downloads rows', (tester, errors) async {
            final s = downloadsScenario;
            s.controller.set([
              s.item(_longTitle, percent: 40),
              s.item(
                'Variable Star',
                state: DownloadEntryState.paused,
                percent: 10,
              ),
              s.item(
                'Gone Missing',
                state: DownloadEntryState.finished,
                percent: 100,
              ),
            ]);
            useRealFontWindow(tester, size, scale, brightness);
            await openDownloadsTab(tester);
            await _expectFits(tester, errors, 'downloads rows');
          });
        });
      }
    }
  }
}
