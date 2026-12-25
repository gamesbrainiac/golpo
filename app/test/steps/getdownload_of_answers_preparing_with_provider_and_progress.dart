import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/preparing_world.dart';

/// Usage: getDownload of {'LibriVox'} answers preparing with provider {'Premiumize'} and progress {0.42}
Future<void> getdownloadOfAnswersPreparingWithProviderAndProgress(
  WidgetTester tester,
  String param1,
  String param2,
  num param3,
) async {
  answerPreparing(
    PreparingDetail(provider: param2, progress: param3.toDouble()),
  );
}
