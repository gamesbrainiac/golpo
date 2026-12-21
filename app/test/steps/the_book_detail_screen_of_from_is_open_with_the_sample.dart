import 'package:flutter_test/flutter_test.dart';

import '../support/book_detail_harness.dart';

/// Usage: the book detail screen of {'Dracula'} from {'Mock Store'} is open with the sample {'https://samples.example.org/dracula.mp3'}
///
/// The plugin declared `samples.example.org`; any other host is off its
/// allowlist.
Future<void> theBookDetailScreenOfFromIsOpenWithTheSample(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) => openBookDetailWithSample(
  tester,
  title: param1,
  source: param2,
  sample: param3,
);
