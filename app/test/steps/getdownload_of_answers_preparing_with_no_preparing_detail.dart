import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: getDownload of {'LibriVox'} answers preparing with no preparing detail
Future<void> getdownloadOfAnswersPreparingWithNoPreparingDetail(
  WidgetTester tester,
  String param1,
) async {
  answerPreparing(null);
}
