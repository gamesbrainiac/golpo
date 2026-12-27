import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/preparing_world.dart';

/// Usage: getDownload of {'LibriVox'} answers preparing with provider {'TorBox'}, progress {0.936} and stage {'queued'}
Future<void> getdownloadOfAnswersPreparingWithProviderProgressAndStage(
  WidgetTester tester,
  String param1,
  String param2,
  num param3,
  String param4,
) async {
  answerPreparing(
    PreparingDetail(
      provider: param2,
      progress: param3.toDouble(),
      stage: PreparingStage.fromWireName(param4)!,
    ),
  );
}
