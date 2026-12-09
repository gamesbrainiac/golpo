import 'package:flutter_test/flutter_test.dart';

/// Usage: the first interactive frame is rendered in under {2} seconds
///
/// Owner-run: asserted by `tools/bench/cold-start.sh` against the budget on
/// the device, never in a widget test.
Future<void> theFirstInteractiveFrameIsRenderedInUnderSeconds(
  WidgetTester tester,
  num param1,
) async {
  throw StateError(
    'Owner-run scenario: needs a device. Run `make bench-cold-start` '
    '(see docs/performance.md); it must not run in a widget test.',
  );
}
