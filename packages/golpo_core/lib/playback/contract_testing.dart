/// TEST SUPPORT ONLY. Contract test suites for the playback interfaces,
/// shared with other packages' tests
/// (`import 'package:golpo_core/playback/contract_testing.dart';`).
/// Not exported from `golpo_core.dart`; production code must not import it.
/// Kept apart from `testing.dart` because it depends on the test framework.
library;

export 'testing/audio_backend_contract.dart';
