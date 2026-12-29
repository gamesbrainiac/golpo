// The gate's way into the device journey "mock-store-corrupt-file" (see
// journey_on_host.dart and mock_store_on_host.dart).
@Timeout(Duration(minutes: 5))
library;

import 'package:flutter_test/flutter_test.dart';

import 'mock_store_on_host.dart';

void main() => mockStoreJourneyOnHost(
  'a damaged file is refused and fetched again on "Retry"',
  'mock-store-corrupt-file',
  (result, log) {
    expect(log.count('POST /v1/purchases'), 1, reason: 'asked to buy once');
    expect(log.count('POST /v1/purchases 201'), 1);
    // Four files, the damaged one once more by itself and once by "Retry".
    expect(log.count('GET /v1/downloads/'), 6);
  },
);
