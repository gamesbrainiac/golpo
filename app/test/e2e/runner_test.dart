// The runner reports a journey that cannot run as failed, with a result file:
// the test command must never wait for one that is already lost.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';

import 'journey_on_host.dart';

void main() {
  test('an unknown journey fails with a result file', () async {
    final result = await journeyOnHost('no-such-journey');
    expect(result['passed'], isFalse);
    expect(result['summary'], contains('unknown journey'));
  });
}
