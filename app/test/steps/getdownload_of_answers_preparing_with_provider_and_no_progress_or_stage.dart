import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/preparing_world.dart';

/// Usage: getDownload of {'LibriVox'} answers preparing with provider {'TorBox'} and no progress or stage
Future<void> getdownloadOfAnswersPreparingWithProviderAndNoProgressOrStage(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  answerPreparing(PreparingDetail(provider: param2));
}
