// The app's release versions against the table shared with
// tools/release/version.mjs (tools/release/test/version-cases.json; the
// Node test reads the same file), so both accept the same tags and order
// them alike (add-open-distribution design D2, task 2.8).
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/updates/release_version.dart';

void main() {
  final table = jsonDecode(
    File('../tools/release/test/version-cases.json').readAsStringSync(),
  ) as Map<String, Object?>;

  test('every valid tag maps to the tool\'s name, code and kind', () {
    final valid = (table['valid']! as List).cast<Map<String, Object?>>();
    expect(valid, isNotEmpty);
    for (final c in valid) {
      final tag = c['tag']! as String;
      final v = ReleaseVersion.tryParseTag(tag);
      expect(v, isNotNull, reason: tag);
      expect(v!.name, c['name'], reason: tag);
      expect(v.code, c['code'], reason: tag);
      expect(v.isPreRelease, c['prerelease'], reason: tag);
      expect(v.tag, tag);
      expect(ReleaseVersion.tryParseName(v.name), v);
    }
  });

  test('every tag the tool refuses is refused', () {
    final invalid = (table['invalid']! as List).cast<String>();
    expect(invalid, isNotEmpty);
    for (final tag in invalid) {
      expect(ReleaseVersion.tryParseTag(tag), isNull, reason: jsonEncode(tag));
    }
  });

  test('the ascending list is strictly ascending, release candidates below '
      'their stable release', () {
    final ascending = (table['ascending']! as List)
        .cast<String>()
        .map((t) => ReleaseVersion.tryParseTag(t)!)
        .toList();
    for (var i = 1; i < ascending.length; i++) {
      expect(
        ascending[i].isNewerThan(ascending[i - 1]),
        isTrue,
        reason: '${ascending[i]} > ${ascending[i - 1]}',
      );
      expect(ascending[i - 1].isNewerThan(ascending[i]), isFalse);
      expect(ascending[i].compareTo(ascending[i - 1]), greaterThan(0));
    }
  });

  test('a name never starts with v', () {
    expect(ReleaseVersion.tryParseName('v1.0.0'), isNull);
    expect(ReleaseVersion.tryParseName('1.0.0')?.name, '1.0.0');
  });
}
