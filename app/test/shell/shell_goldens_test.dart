// Regenerate the goldens from the `app/` directory with:
//   fvm flutter test --update-goldens --tags golden test/shell/shell_goldens_test.dart
import 'dart:ui' show Brightness;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/shell/destinations.dart';

import '../support/device_fixtures.dart';
import '../support/shell_harness.dart';
import '../theme/font_loader.dart';

void main() {
  setUpAll(loadGolpoFonts);

  for (final (name, model, landscape, location) in [
    ('phone_landscape', phone, true, AppRoutes.library),
    ('phone_landscape_search', phone, true, AppRoutes.search),
    ('tablet_landscape', tablet, true, AppRoutes.library),
  ]) {
    testWidgets('shell golden $name in dark theme', (tester) async {
      useDevice(tester, model, landscape: landscape, cutout: true);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await pumpGolpoApp(tester, location: location);
      if (location == AppRoutes.library) await showLibraryRows(tester, 40);
      await expectLater(
        find.byType(GolpoApp),
        matchesGoldenFile('goldens/shell_${name}_dark.png'),
      );
    }, tags: ['golden']);
  }
}
