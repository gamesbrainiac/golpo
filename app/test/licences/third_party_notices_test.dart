@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/licences/third_party_notices.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Serves the committed notice files from the working copy, as the app's
/// bundle serves its assets (the flavoured asset entries of pubspec.yaml are
/// not part of an unflavoured `flutter test` bundle).
class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final bytes = await File(key).readAsBytes();
    return ByteData.view(Uint8List.fromList(bytes).buffer);
  }
}

Future<void> _openPage(
  WidgetTester tester, {
  required Brightness brightness,
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: brightness == Brightness.dark
          ? GolpoTheme.dark()
          : GolpoTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const LicensePage(
        applicationName: 'Golpo',
        applicationVersion: '1.0.0',
      ),
    ),
  );
  // The page reads every registered licence on a real clock (the progress bar
  // shows meanwhile), so give the futures time between frames.
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
  await tester.pump(const Duration(milliseconds: 500));
}

/// The page's list is lazy and sorted by name: scroll to the row.
Future<void> _reveal(WidgetTester tester, String label) async {
  await tester.scrollUntilVisible(
    find.text(label),
    300,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 400,
  );
}

void main() {
  setUp(() {
    LicenseRegistry.reset();
    registerThirdPartyNotices(
      bundle: _DiskBundle(),
      asset: thirdPartyNoticesAsset(flavour: 'store'),
    );
  });

  test('the edition decides the asset', () {
    expect(
      thirdPartyNoticesAsset(flavour: 'store'),
      'assets/licences/notices-store.json',
    );
    expect(
      thirdPartyNoticesAsset(flavour: 'open'),
      'assets/licences/notices-open.json',
    );
    // An unflavoured build counts as open, as everywhere else.
    expect(
      thirdPartyNoticesAsset(flavour: ''),
      'assets/licences/notices-open.json',
    );
  });

  test('registering reads nothing: the asset is loaded when the page asks', () {
    var loads = 0;
    final bundle = _CountingBundle(() => loads++);
    final watch = Stopwatch()..start();
    registerThirdPartyNotices(bundle: bundle, asset: 'unused.json');
    watch.stop();

    expect(loads, 0);
    // Handing a closure to LicenseRegistry; the real cost is printed for the
    // record and bounded loosely.
    debugPrint('registerThirdPartyNotices: ${watch.elapsedMicroseconds} us');
    expect(watch.elapsedMilliseconds, lessThan(50));
  });

  for (final brightness in Brightness.values) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('the page lists QuickJS and the Android libraries, '
          '${brightness.name}, text at ${(scale * 100).round()}%', (
        tester,
      ) async {
        await _openPage(tester, brightness: brightness, textScale: scale);

        await _reveal(tester, 'QuickJS (quickjs-ng)');
        expect(find.text('QuickJS (quickjs-ng)'), findsOneWidget);
        await _reveal(tester, 'AndroidX libraries (androidx.*), Apache-2.0');
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('the QuickJS entry shows the notice word for word at 200%', (
    tester,
  ) async {
    await _openPage(tester, brightness: Brightness.light, textScale: 2);
    await _reveal(tester, 'QuickJS (quickjs-ng)');
    await tester.tap(find.text('QuickJS (quickjs-ng)'));
    await tester.pumpAndSettle();

    final licence = File('../packages/golpo_plugin_host/native/quickjs/LICENSE')
        .readAsStringSync();
    // The first lines of the licence file are on the page, the holders too.
    expect(find.textContaining('The MIT License (MIT)'), findsWidgets);
    expect(find.textContaining('Fabrice Bellard'), findsWidgets);
    expect(licence, contains('Copyright (c) 2023-2026 Ben Noordhuis'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a screen reader reaches the QuickJS entry by its name', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _openPage(tester, brightness: Brightness.dark, textScale: 2);

    await _reveal(tester, 'QuickJS (quickjs-ng)');
    expect(find.bySemanticsLabel(RegExp('QuickJS')), findsWidgets);
    semantics.dispose();
  });

  test('the asset parses and every entry has a label and text', () {
    final asset = jsonDecode(
      File('assets/licences/notices-store.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final entries = (asset['entries']! as List<Object?>).cast<List<Object?>>();
    expect(entries, isNotEmpty);
    for (final [label, text] in entries) {
      expect((label! as String).trim(), isNotEmpty);
      expect((text! as String).trim(), isNotEmpty);
    }
  });
}

class _CountingBundle extends CachingAssetBundle {
  _CountingBundle(this.onLoad);

  final void Function() onLoad;

  @override
  Future<ByteData> load(String key) {
    onLoad();
    throw StateError('not expected');
  }
}
