// Runs ONE journey inside the app process and writes what happened to files
// the test command reads (docs/device-tests.md). There is no `flutter test`,
// `flutter drive` or VM service connection on the other side: those choose
// the device, install and uninstall by themselves, which is what
// `make e2e-android` and `make e2e-ios` exist to avoid.
//
// Files in the output folder:
//   <journey>.log            everything the tests printed
//   <journey>-<name>.png     pictures the app drew of itself
//   <journey>.json           written last, whole: {"passed", "summary",
//                            "pictures", "report"}; its presence means the journey
//                            ended
//
// The verdict is `flutter_test`'s own closing line ("All tests passed!"):
// a test file started without a test runner reports through `print`, and that
// covers plain tests, widget tests and set-up failures alike.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'environment.dart';
import 'journeys.dart';

/// The asset of the test copy that holds the repository files the journeys
/// read (`tools/e2e-android/fixtures.mjs`).
const fixturesAsset = 'e2e/fixtures.json';

final _verdict = RegExp(
  r'^\d+:\d+ \+\d+.*: (All tests passed!|Some tests failed\.|All tests skipped\.)$',
);

/// Runs the journey [name] and completes with whether it passed, after its
/// result file is written into [out].
Future<bool> runJourney(
  String name,
  Directory out, {
  Future<String> Function() loadFixtures = _fixturesFromBundle,
}) {
  final journey = journeys[name];
  out.createSync(recursive: true);
  final log = File('${out.path}/$name.log')..writeAsStringSync('');
  final finished = Completer<bool>();
  final pictures = <String>[];
  final lines = <String>[];
  final pending = <Future<void>>[];

  Future<void> finish(bool passed, String summary) async {
    if (finished.isCompleted) return;
    finished.complete(passed);
    try {
      await Future.wait(pending).timeout(const Duration(seconds: 10));
    } on Object {
      // A missing picture never changes a verdict.
    }
    final result = File('${out.path}/$name.json');
    File('${result.path}.tmp')
      ..writeAsStringSync(
        jsonEncode({
          'passed': passed,
          'summary': summary,
          'pictures': pictures,
          'report': lines,
        }),
        flush: true,
      )
      ..renameSync(result.path);
  }

  Future<void> save(String label) {
    final file = '$name-$label.png';
    final image = _drawNow();
    if (image == null || pictures.contains(file)) return Future.value();
    // In the root zone: a journey in simulated time would never finish it.
    final done = Zone.root.run(() async {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) return;
      File('${out.path}/$file').writeAsBytesSync(Uint8List.sublistView(data));
      pictures.add(file);
    });
    pending.add(done.then((_) {}, onError: (Object _) {}));
    return done;
  }

  void line(Zone self, ZoneDelegate parent, Zone zone, String text) {
    log.writeAsStringSync('$text\n', mode: FileMode.append);
    parent.print(zone, text);
    final end = _verdict.firstMatch(text)?.group(1);
    if (end != null) {
      Zone.root.run(() => unawaited(finish(end == 'All tests passed!', text)));
    }
  }

  runZonedGuarded(
    () {
      if (journey == null) throw ArgumentError('unknown journey "$name"');
      if (journey.simulatedTime) {
        AutomatedTestWidgetsFlutterBinding.ensureInitialized();
      } else {
        IntegrationTestWidgetsFlutterBinding.ensureInitialized();
      }
      runningJourney = (name: name, folder: out);
      takePicture = save;
      takeReport = lines.add;
      final report = reportTestException;
      reportTestException = (details, description) {
        // Before the tree is replaced: what a failing widget test looked at.
        unawaited(save('failure'));
        report(details, description);
      };
      // Declared first, so it runs before the journey's own set-up.
      setUpAll(() async {
        final app = await _unpack(await loadFixtures(), out);
        Directory.current = app;
      });
      journey.declare();
    },
    (error, stack) {
      log.writeAsStringSync('$error\n$stack\n', mode: FileMode.append);
      Zone.root.run(() => unawaited(finish(false, 'uncaught: $error')));
    },
    // Outside any test runner (as on a device), also when the host's own
    // test calls this.
    zoneValues: {#test.declarer: null},
    zoneSpecification: ZoneSpecification(print: line),
  );
  return finished.future;
}

Future<String> _fixturesFromBundle() => rootBundle.loadString(fixturesAsset);

/// Writes the fixture files under `<out>/tree` and answers its `app` folder:
/// the journeys use paths relative to `app/`, as in the repository.
Future<Directory> _unpack(String fixtures, Directory out) async {
  final tree = Directory('${out.path}/tree');
  if (tree.existsSync()) tree.deleteSync(recursive: true);
  final files = jsonDecode(fixtures) as Map<String, Object?>;
  for (final MapEntry(:key, :value) in files.entries) {
    File('${tree.path}/$key')
      ..createSync(recursive: true)
      ..writeAsBytesSync(base64Decode(value! as String));
  }
  return Directory('${tree.path}/app')..createSync(recursive: true);
}

/// The app's own last drawn layers as an image, or null when nothing is
/// drawn.
ui.Image? _drawNow() {
  try {
    final view = RendererBinding.instance.renderViews.first;
    final layer = view.debugLayer;
    if (layer is! OffsetLayer) return null;
    return layer.toImageSync(Offset.zero & view.flutterView.physicalSize);
  } on Object {
    return null;
  }
}
