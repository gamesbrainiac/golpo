// Goldens of the Library and Downloads at the largest Android font size
// (2.0) with the app's own Inter and Sora (LIB-321). Regenerate from `app/`:
//   fvm flutter test --update-goldens test/features/library/large_text_goldens_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/downloads_harness.dart';
import '../../support/library_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/real_font_harness.dart';
import '../../support/shell_harness.dart';

Future<void> _seed() async {
  await testLibrary.addFolder('Sci-fi');
  await testLibrary.addBook('Variable Star', author: 'Philip K. Dick');
  await testLibrary.addBook('Walden', finished: true);
  await testLibrary.repository.createBook(
    const NewBook(
      title: 'Gone Missing',
      files: [NewBookFile(relativePath: 'gone.mp3', durationMs: 3600000)],
    ),
  );
}

void main() {
  setUpAll(useRealFonts);

  for (final (name, size, brightness) in const [
    ('tablet_landscape_dark', Size(1280, 800), Brightness.dark),
    ('tablet_portrait_light', Size(800, 1280), Brightness.light),
    ('phone_portrait_dark', Size(360, 640), Brightness.dark),
    ('phone_landscape_light', Size(800, 360), Brightness.light),
  ]) {
    testWidgets('the library at text 2.0, $name', tags: ['golden'], (
      tester,
    ) async {
      playerScenario.title = 'Pleasant Grove Chronicle';
      playerScenario.author = 'William Browne';
      useRealFontWindow(tester, size, 2, brightness);
      await pumpGolpoApp(tester);
      await ensureBookLoaded(tester);
      await _seed();
      await tester.pumpAndSettle();
      expect(find.byKey(miniPlayerKey), findsOneWidget);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/library_text200_$name.png'),
      );
    });
  }

  for (final (name, size, brightness) in const [
    ('tablet_landscape_dark', Size(1280, 800), Brightness.dark),
    ('phone_portrait_light', Size(360, 640), Brightness.light),
  ]) {
    testWidgets('downloads at text 2.0, $name', tags: ['golden'], (
      tester,
    ) async {
      final s = downloadsScenario;
      s.controller.set([
        s.item('Pleasant Grove Chronicle', percent: 40),
        s.item('Variable Star', state: DownloadEntryState.paused, percent: 10),
      ]);
      useRealFontWindow(tester, size, 2, brightness);
      await openDownloadsTab(tester);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/downloads_text200_$name.png'),
      );
    });
  }
}
