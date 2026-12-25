import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import 'the_platform_makes_an_automatic_cloud_backup_of_the_app.dart';

/// Usage: the audio and cover storage directories are excluded from it
Future<void> theAudioAndCoverStorageDirectoriesAreExcludedFromIt(
  WidgetTester tester,
) async {
  expect(cloudBackupRules, isNotEmpty);
  for (final rules in cloudBackupRules.values) {
    expect(
      rules,
      containsAll([
        'file/${ImportLayout.booksDirectory}',
        'file/${ImportLayout.coversDirectory}',
      ]),
    );
  }
}
