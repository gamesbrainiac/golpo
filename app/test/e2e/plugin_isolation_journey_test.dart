// The gate's way into the device journey "plugin-isolation" (see
// journey_on_host.dart): the plugins really run away, the figures for sound
// and frames are printed and not judged.
@Timeout(Duration(seconds: 240))
library;

import 'package:flutter_test/flutter_test.dart';

import 'journey_on_host.dart';

void main() {
  test('runaway plugins end as the spec says while a book plays', () async {
    final result = await journeyOnHost('plugin-isolation');
    expect(result['passed'], isTrue, reason: '${result['log']}');
    expect('${result['log']}', contains('ISOLATION verdict: no problem'));
  });
}
