import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/flavour/flavour.dart';

import '../support/remote_flavour_inputs.dart';

/// Usage: the open-only features remain absent
///
/// In a store build there is no update check, no releases repository and the
/// store's sign-in scheme. A process compiled as the open edition has them by
/// its own define, so it checks that they are exactly what that define says;
/// the store half runs under the store defines (`tools/test.sh`).
Future<void> theOpenonlyFeaturesRemainAbsent(WidgetTester tester) async {
  final after = remoteRunOfScenario!.after;
  expect(after.updateChecks, !compiledAsStore);
  expect(
    after.releasesRepo == null,
    compiledAsStore || golpoReleasesRepo == null,
  );
  expect(after.flavour == Flavour.store, compiledAsStore);
  expect(
    after.signInScheme,
    compiledAsStore ? 'golpo-plugin' : 'golpo-open-plugin',
  );
}
