import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/preparing_world.dart';

/// Usage: getDownload of {'LibriVox'} answers preparing with provider {'Premiumize'} and progress {0.42}, then with progress {0.6}
Future<void>
getdownloadOfAnswersPreparingWithProviderAndProgressThenWithProgress(
  WidgetTester tester,
  String param1,
  String param2,
  num param3,
  num param4,
) async {
  final world = preparingWorld;
  world.descriptors.handler = (_) async => StartDescriptorFailed(
    'rate-limited',
    retryAfterSeconds: 30,
    pluginHasAccount: false,
    preparing: PreparingDetail(
      provider: param2,
      // The first call (the tap) says param3, every later one param4.
      progress: (world.descriptors.calls <= 1 ? param3 : param4).toDouble(),
    ),
  );
}
