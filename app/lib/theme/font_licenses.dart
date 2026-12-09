import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Registers the bundled font licences so they appear on the licences page.
void registerFontLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final (family, asset) in const [
      ('Sora', 'assets/fonts/Sora-OFL.txt'),
      ('Inter', 'assets/fonts/Inter-OFL.txt'),
    ]) {
      final text = await rootBundle.loadString(asset);
      yield LicenseEntryWithLineBreaks([family], text);
    }
  });
}
