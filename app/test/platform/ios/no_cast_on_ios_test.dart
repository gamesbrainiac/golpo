@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The iOS project has no Cast (owner decision of 2026-12-26, add-playback
/// task 7.22): no Google Cast library and no Bonjour entry, so it searches the
/// local network for nothing. The one local network text is for the listener's
/// own AI server (add-book-summaries, SUM-202), and says so. Anything else that
/// needs local network access on iOS must change this test on purpose.
Directory _repo() {
  var d = Directory.current.absolute;
  while (!File('${d.path}/Makefile').existsSync()) {
    final up = d.parent;
    if (up.path == d.path) fail('repository root not found');
    d = up;
  }
  return d;
}

Iterable<File> _iosFiles() sync* {
  final root = Directory('${_repo().path}/app/ios');
  for (final entity in root.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final name = entity.path.split('/').last;
    if (name.endsWith('.png') || name.endsWith('.svg')) continue;
    yield entity;
  }
}

void main() {
  test('the iOS project holds no Google Cast library or Bonjour entry', () {
    final pattern = RegExp(
      'googlecast|google[ _-]?cast|GCKCast|NSBonjourServices|_tcp',
      caseSensitive: false,
    );
    final hits = <String>[];
    var files = 0;
    for (final file in _iosFiles()) {
      files++;
      final text = file.readAsStringSync();
      if (pattern.hasMatch(text)) hits.add(file.path);
    }
    expect(files, greaterThan(10), reason: 'the iOS files were found');
    expect(hits, isEmpty);
  });

  test(
    'Info.plist has the local network text of the AI server, no Bonjour',
    () {
      final plist = File('${_repo().path}/app/ios/Runner/Info.plist')
          .readAsStringSync();
      expect(plist, contains('UIBackgroundModes'), reason: 'the right file');
      // Both editions are built from this one file.
      final text = RegExp(
        r'<key>NSLocalNetworkUsageDescription</key>\s*<string>(.*?)</string>',
      ).allMatches(plist).single.group(1);
      expect(text, contains('the AI server on your home network'));
      expect(text!.toLowerCase(), isNot(matches('cast|speaker|play')));
      expect(plist, isNot(contains('NSBonjourServices')));
      expect(plist.toLowerCase(), isNot(contains('googlecast')));
    },
  );

  test('no pubspec depends on a Cast plugin for iOS', () {
    final root = _repo().path;
    for (final path in [
      'app/pubspec.yaml',
      'pubspec.yaml',
      'packages/golpo_core/pubspec.yaml',
      'packages/golpo_plugin_host/pubspec.yaml',
    ]) {
      final file = File('$root/$path');
      if (!file.existsSync()) continue;
      expect(
        file.readAsStringSync(),
        isNot(
          matches(
            RegExp(r'^\s+\w*(chrome_?cast|google_?cast)\w*:', multiLine: true),
          ),
        ),
        reason: path,
      );
    }
  });
}
