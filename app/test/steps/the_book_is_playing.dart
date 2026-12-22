import 'package:flutter_test/flutter_test.dart';

import '../support/read_card_harness.dart';

/// Usage: the book {'Dune'} is playing
///
/// Seeds the book; it is loaded and played when the screen opens.
Future<void> theBookIsPlaying(WidgetTester tester, String param1) =>
    seedPlayingBook(param1);
