// The gate's way into the device journey "plugin-journey" (see
// journey_on_host.dart), with an in-memory secure store. It takes about a minute and a
// half, in real time.
@Timeout(Duration(seconds: 240))
library;

import 'package:flutter_test/flutter_test.dart';

import 'journey_on_host.dart';

void main() {
  test(
    'a plugin is installed from a file, used, updated and removed',
    () async {
      final result = await journeyOnHost('plugin-journey');
      expect(result['passed'], isTrue, reason: '${result['log']}');
      expect(
        result['pictures'],
        unorderedEquals([
          for (final p in ['consent', 'search', 'new-access', 'removed'])
            'plugin-journey-$p.png',
        ]),
      );
    },
  );
}
