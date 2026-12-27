// The gate's way into the device journey "search-download-play" (see
// journey_on_host.dart), with the fake audio backend.
@Timeout(Duration(seconds: 240))
library;

import 'package:flutter_test/flutter_test.dart';

import 'journey_on_host.dart';

void main() {
  test(
    'a free book and one for a credit are found, downloaded and played',
    () async {
      final result = await journeyOnHost('search-download-play');
      expect(result['passed'], isTrue, reason: '${result['log']}');
      final pictures = [
        for (final name in [
          'search',
          'downloaded',
          'playing',
          'details',
          'confirmation',
          'listening',
          'finished',
        ])
          'search-download-play-$name.png',
      ];
      expect(result['pictures'], unorderedEquals(pictures));
      expect(result['files'], containsAll(pictures));
    },
  );
}
