// The gate's way into the device journey "plugin-sandbox" (see
// journey_on_host.dart).
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';

import 'journey_on_host.dart';

void main() {
  test('the bundled plugins are seeded and one answers', () async {
    final result = await journeyOnHost('plugin-sandbox');
    expect(result['passed'], isTrue, reason: '${result['log']}');
  });
}
