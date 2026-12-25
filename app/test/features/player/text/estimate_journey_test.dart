// The gate's way into the estimate journey of task 3.25: the journey itself is
// `integration_test/estimate_test.dart`; `flutter test` in `app/` only looks
// under `test/`, so this file runs the same `main` on the host.
@Tags(['text-reader'])
@Timeout(Duration(seconds: 90))
library;

import 'package:flutter_test/flutter_test.dart';

import '../../../../integration_test/estimate_test.dart' as journey;

void main() => journey.main();
