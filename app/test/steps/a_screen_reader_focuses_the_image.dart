import 'package:flutter_test/flutter_test.dart';

import '../support/reader_a11y_harness.dart';

/// Usage: a screen reader focuses the image
///
/// The second image: the node a screen reader reaches that says "Illustration".
Future<void> aScreenReaderFocusesTheImage(WidgetTester tester) async {
  final images = [
    for (final d in readerSemantics(tester))
      if (d.flagsCollection.isImage) d.label,
  ];
  readerA11y.focused = images.length > 1 ? images[1] : null;
}
