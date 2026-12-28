// The gate's way into the device journey "download-faults" (see
// journey_on_host.dart).
@Timeout(Duration(seconds: 240))
library;

import 'package:flutter_test/flutter_test.dart';

import 'journey_on_host.dart';

void main() {
  test('a download survives a kill, expired links, no Wi-Fi, a full disk and '
      'an expired sign-in', () async {
    final result = await journeyOnHost('download-faults');
    expect(result['passed'], isTrue, reason: '${result['log']}');
    final pictures = [
      for (final name in ['killed', 'no-wifi', 'disk-full', 'signed-out'])
        'download-faults-$name.png',
    ];
    expect(result['pictures'], unorderedEquals(pictures));
    expect(result['files'], containsAll(pictures));
  });
}
