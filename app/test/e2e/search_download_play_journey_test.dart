// The gate's way into the device journey "search-download-play" (see
// journey_on_host.dart), with the fake audio backend.
@Timeout(Duration(seconds: 90))
library;

import 'package:flutter_test/flutter_test.dart';

import 'journey_on_host.dart';

void main() {
  test('a book is found, downloaded and played', () async {
    final result = await journeyOnHost('search-download-play');
    expect(result['passed'], isTrue, reason: '${result['log']}');
    final pictures = [
      'search-download-play-search.png',
      'search-download-play-downloaded.png',
      'search-download-play-playing.png',
    ];
    expect(result['pictures'], unorderedEquals(pictures));
    expect(result['files'], containsAll(pictures));
  });
}
