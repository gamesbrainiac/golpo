// The gate's way into the device journey "mock-store" (see
// journey_on_host.dart and mock_store_on_host.dart), with the fake audio
// backend.
@Timeout(Duration(minutes: 5))
library;

import 'package:flutter_test/flutter_test.dart';

import 'mock_store_on_host.dart';

void main() => mockStoreJourneyOnHost(
  'a plugin is installed by link and a book bought, downloaded and played',
  'mock-store',
  (result, log) {
    expect(result['report'], [
      'credits of the store account: 3 before, 2 after',
    ]);
    final pictures = [
      for (final name in [
        'consent',
        'account',
        'confirmation',
        'library',
        'playing',
        'balance',
      ])
        'mock-store-$name.png',
    ];
    expect(result['pictures'], unorderedEquals(pictures));
    // What the store saw: one purchase, and each file fetched once.
    expect(log.count('POST /v1/purchases 201'), 1);
    expect(log.count('GET /v1/downloads/'), 4);
  },
);
