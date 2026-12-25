// The gate's way into the playback journey of task 6.1: the journey itself is
// `integration_test/playback_journey_test.dart`; `flutter test` in `app/`
// only looks under `test/`, so this file runs the same `main` on the host.
@Tags(['player-ui'])
@Timeout(Duration(seconds: 90))
library;

import 'package:flutter_test/flutter_test.dart';

import '../../../integration_test/playback_journey_test.dart' as journey;

void main() => journey.main();
