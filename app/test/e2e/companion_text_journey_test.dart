// The gate's way into the device journey "companion-text" (see
// journey_on_host.dart), with the fake audio backend in real time.
@Timeout(Duration(seconds: 120))
library;

import 'package:flutter_test/flutter_test.dart';

import 'journey_on_host.dart';

void main() {
  test('a text is found, linked, read along and listened from', () async {
    final result = await journeyOnHost('companion-text');
    expect(result['passed'], isTrue, reason: '${result['log']}');
    final pictures = [
      for (final name in [
        'search',
        'choose',
        'card',
        'chapter-1',
        'followed',
        'chapter-10',
        'listening',
      ])
        'companion-text-$name.png',
    ];
    expect(result['pictures'], unorderedEquals(pictures));
    expect(result['files'], containsAll(pictures));
  });
}
