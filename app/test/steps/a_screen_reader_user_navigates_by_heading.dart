import 'package:flutter_test/flutter_test.dart';

import '../support/reader_a11y_harness.dart';

/// Usage: a screen reader user navigates by heading
///
/// Collects the nodes that are headings, in the order a screen reader reaches
/// them.
Future<void> aScreenReaderUserNavigatesByHeading(WidgetTester tester) async {
  readerA11y.headings = [
    for (final d in readerSemantics(tester))
      if (d.flagsCollection.isHeader) (d.label, d.headingLevel),
  ];
}
