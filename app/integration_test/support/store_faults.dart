// The mock store's faults, as a journey asks for them. The app under test must
// not know the token of the store's admin interface, so the journey only
// writes the name of a fault into its output folder; the test command on the
// computer (tools/e2e-android/store-faults.mjs, which also lists the faults)
// finds it there, tells the store, and answers. It clears every fault when the
// journey has ended, however it ended.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../e2e/environment.dart';
import 'plugin_world.dart';

final class StoreFaults {
  StoreFaults(this._tester);

  final WidgetTester _tester;
  var _asked = 0;

  /// Switches [fault] on; it stays on until [clear], unless it is one that
  /// ends by itself.
  Future<void> set(String fault) async {
    final (:name, :folder) = runningJourney!;
    final n = ++_asked;
    File('${folder.path}/$name-ask.tmp')
      ..writeAsStringSync(jsonEncode({'n': n, 'fault': fault}), flush: true)
      ..renameSync('${folder.path}/$name-ask.json');
    final answer = File('${folder.path}/fault-answer');
    await until(_tester, 'the fault "$fault" is switched', () {
      final said = answer.existsSync() ? answer.readAsStringSync().trim() : '';
      if (said == '$n failed') fail('the store did not take "$fault"');
      return said == '$n ok';
    });
    debugPrint('  fault: $fault');
  }

  /// Switches every fault off.
  Future<void> clear() => set('none');
}
