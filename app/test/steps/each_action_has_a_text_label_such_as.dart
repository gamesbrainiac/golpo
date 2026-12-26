import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_text.dart';

import '../support/notification_privacy_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: each action has a text label such as {'Pause Dracula'}
Future<void> eachActionHasATextLabelSuchAs(
  WidgetTester tester,
  String param1,
) async {
  final w = privacyWorld;
  expect(DownloadsText.label(w.summary.actionLabel, w.summary.title), param1);
  var actions = 0;
  for (final n in w.notifications) {
    for (final a in n.actions) {
      actions++;
      final spoken = a.spokenLabel ?? a.label;
      expect(spoken, startsWith(a.label), reason: spoken);
      expect(spoken, endsWith('Dracula'), reason: '$spoken names its title');
    }
  }
  expect(actions, 2, reason: 'Play and Sign in');
  releaseScreenReader();
}
