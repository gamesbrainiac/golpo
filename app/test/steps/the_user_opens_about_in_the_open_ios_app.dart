import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/updates/update_providers.dart';
import 'package:golpo/flavour/flavour.dart';

import '../support/about_harness.dart';
import '../support/update_check_harness.dart';

/// Usage: the user opens About in the open iOS app
///
/// About of the open flavour on iOS, at the scenario's text size.
Future<void> theUserOpensAboutInTheOpenIosApp(WidgetTester tester) => pumpAbout(
  tester,
  flavour: Flavour.open,
  platform: TargetPlatform.iOS,
  overrides: [updateReleasesRepoProvider.overrideWithValue(testReleasesRepo)],
);
