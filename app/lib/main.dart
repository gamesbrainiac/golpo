import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/app.dart';
import 'package:golpo/theme/font_licenses.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  registerFontLicenses();
  runApp(const ProviderScope(child: GolpoApp()));
}
