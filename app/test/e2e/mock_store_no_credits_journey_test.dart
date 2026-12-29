// The gate's way into the device journey "mock-store-no-credits" (see
// journey_on_host.dart and mock_store_on_host.dart).
@Timeout(Duration(minutes: 5))
library;

import 'package:flutter_test/flutter_test.dart';

import 'mock_store_on_host.dart';

void main() => mockStoreJourneyOnHost(
  'an account without credits gets an explanation',
  'mock-store-no-credits',
  (result, log) {
    expect(log.count('POST /v1/purchases'), 0);
    expect(log.count('GET /v1/downloads/'), 0);
  },
);
