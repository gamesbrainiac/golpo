// The gate's way into the device journey "grouping" (see
// journey_on_host.dart). It takes some seconds, in real time.
@Timeout(Duration(seconds: 150))
library;

import 'package:flutter_test/flutter_test.dart';

import 'journey_on_host.dart';

void main() {
  test('books are grouped, taken back, added and kept', () async {
    final result = await journeyOnHost('grouping');
    expect(result['passed'], isTrue, reason: '${result['log']}');
    expect(
      result['pictures'],
      unorderedEquals([
        for (final p in ['over-a-book', 'grouped', 'move-to'])
          'grouping-$p.png',
      ]),
    );
  });
}
