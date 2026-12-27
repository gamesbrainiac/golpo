// The sign-in web view adds no script bridge (design D7: "no JavaScript
// channels or user scripts"; task 4.8), checked on the source of the app's
// shipped code: nothing under lib/ may add a JavaScript channel, run
// JavaScript in a page, hook the console, load HTML of its own or install a
// download or file handler, and the sign-in feature is the only user of
// webview_flutter.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/flavour/flavour.dart';

import '../../../support/android_callback_scheme.dart';

Map<String, String> _sources(String root) => {
  for (final f in Directory(root).listSync(recursive: true).whereType<File>())
    if (f.path.endsWith('.dart'))
      f.path.replaceAll(r'\', '/'): f.readAsStringSync().replaceAll(
        RegExp(r'//.*$', multiLine: true),
        '',
      ),
};

void main() {
  final app = _sources('lib');

  test('no JavaScript bridge, injected script, console hook or own HTML', () {
    final forbidden = RegExp(
      r'addJavaScriptChannel|removeJavaScriptChannel|runJavaScript|'
      r'JavaScriptChannel|setOnConsoleMessage|loadHtmlString|\bloadFile\b|'
      r'loadFlutterAsset|addUserScript|WKUserScript|evaluateJavaScript|'
      r'setOnJavaScript(Alert|Confirm|TextInput)Dialog|'
      r'setCustomWidgetCallbacks|setOnDownload|DownloadListener',
    );
    // `\bloadFile\b`: the web view method, not the core's
    // `DownloadFileState` (whose name contains the same letters).
    final hits = [
      for (final MapEntry(:key, :value) in app.entries)
        for (final m in forbidden.allMatches(value)) '$key: ${m[0]}',
    ];
    expect(hits, isEmpty);
  });

  test('only the sign-in feature uses a web view', () {
    final users = [
      for (final MapEntry(:key, :value) in app.entries)
        if (value.contains('package:webview_flutter')) key,
    ];
    expect(users, [
      'lib/features/plugins/sign_in/sign_in_platform_web_view.dart',
    ]);
  });

  test('the native store channel registers no script handler', () {
    final swift = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    final kotlin = File(
      'android/app/src/main/kotlin/me/nafiulis/golpo/SignInStore.kt',
    ).readAsStringSync();
    for (final source in [swift, kotlin]) {
      expect(source, isNot(contains('addJavascriptInterface')));
      expect(source, isNot(contains('WKScriptMessageHandler')));
      expect(source, isNot(contains('evaluateJavaScript')));
    }
  });

  test('iOS registers no URL scheme: ASWebAuthenticationSession and the '
      'web view intercept the callback themselves', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist, isNot(contains('CFBundleURLSchemes')));
    for (final flavour in Flavour.values) {
      expect(plist, isNot(contains(flavour.signIn.scheme)));
    }
  });

  test('Android registers only the flavour\'s callback scheme, host '
      '"callback", on the sign-in callback activity', () {
    expect(registeredCallbackSchemes(), [r'${golpoCallbackScheme}']);
    expect(
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
      contains('android:host="callback"'),
    );
    // The scheme the app gives the plugin host and the one Gradle registers
    // follow the same define to the same value, for each edition and for a
    // build without defines (which is open in both).
    expect(Flavour.store.signIn.scheme, 'golpo-plugin');
    expect(Flavour.open.signIn.scheme, 'golpo-open-plugin');
    expect(gradleCallbackScheme('store'), Flavour.store.signIn.scheme);
    expect(gradleCallbackScheme('open'), Flavour.open.signIn.scheme);
    expect(gradleCallbackScheme(''), Flavour.open.signIn.scheme);
    // This build, whichever edition the test run compiles.
    expect(
      gradleCallbackScheme(golpoFlavourDefine),
      golpoFlavour.signIn.scheme,
    );
  });
}
