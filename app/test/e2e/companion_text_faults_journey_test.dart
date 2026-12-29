// The gate's way into the device journey "companion-text-faults" (see
// journey_on_host.dart), with the fake audio backend in real time.
@Timeout(Duration(seconds: 450))
library;

import 'package:flutter_test/flutter_test.dart';

import 'journey_on_host.dart';

void main() {
  test('a kill, a lost cache, a removed plugin and a damaged file cost neither '
      'the text nor the sound', () async {
    final result = await journeyOnHost('companion-text-faults');
    expect(result['passed'], isTrue, reason: '${result['log']}');
    final pictures = [
      for (final name in [
        'downloading',
        'after-kill',
        'preparing',
        'remove',
        'after-removal',
        'damaged',
      ])
        'companion-text-faults-$name.png',
    ];
    expect(result['pictures'], unorderedEquals(pictures));
    expect(result['files'], containsAll(pictures));
  });
}
