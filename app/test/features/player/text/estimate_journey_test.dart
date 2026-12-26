// The gate's way into the estimate journey of task 3.25: the journey itself is
// `integration_test/estimate_test.dart`; `flutter test` in `app/` only looks
// under `test/`, so this file runs the same `main` on the host. With the app's
// fonts, as on a device: the test font's square letters give other line breaks
// and put other paragraphs on the page (FND-727). The reader's serif is the
// platform's own and not in the repository, so Inter stands in for it.
@Tags(['text-reader'])
@Timeout(Duration(seconds: 90))
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart';

import '../../../../integration_test/estimate_test.dart' as journey;
import '../../../theme/font_loader.dart';

void main() {
  setUpAll(() async {
    await ensureGolpoFonts();
    final inter = File('assets/fonts/Inter.ttf').readAsBytesSync();
    await (FontLoader(
      readerSerifFamily,
    )..addFont(Future.value(ByteData.sublistView(inter)))).load();
  });

  journey.main();
}
