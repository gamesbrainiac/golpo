// The gate's way into the performance tests of task 2.19: the tests are
// `integration_test/text_reader_perf_test.dart`; `flutter test` in `app/` only
// looks under `test/`, so this file runs the same `main` on the host, and
// never takes a connected device (see the comment of that file).
@Tags(['text-reader'])
@Timeout(Duration(seconds: 240))
library;

import 'package:flutter_test/flutter_test.dart';

import '../../../../integration_test/text_reader_perf_test.dart' as perf;

void main() => perf.main();
