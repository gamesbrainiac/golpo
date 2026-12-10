import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

bool _fontsLoaded = false;

/// [loadGolpoFonts] once per test process, for steps that measure text.
Future<void> ensureGolpoFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;
  await loadGolpoFonts();
}

/// Loads the bundled Sora and Inter files (and the SDK icon font) so tests render real glyphs.
Future<void> loadGolpoFonts() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final (family, file) in const [
    ('Sora', 'assets/fonts/Sora.ttf'),
    ('Inter', 'assets/fonts/Inter.ttf'),
  ]) {
    final bytes = File(file).readAsBytesSync();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  }

  // Icons render as boxes in tests unless the SDK's icon font is loaded too.
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) {
    final icons = File(
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (icons.existsSync()) {
      final loader = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
      await loader.load();
    }
  }
}
