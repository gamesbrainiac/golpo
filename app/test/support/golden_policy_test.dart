@Timeout(Duration(seconds: 30))
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'golden_policy.dart';

class _Recording extends GoldenFileComparator {
  final updates = <Uri>[];
  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async => false;
  @override
  Future<void> update(Uri golden, Uint8List imageBytes) async =>
      updates.add(golden);
  @override
  Uri getTestUri(Uri key, int? version) => key;
}

void main() {
  final bytes = Uint8List.fromList([1, 2, 3]);
  final golden = Uri.parse('goldens/x.png');

  test('on macOS the real comparator is used', () async {
    final real = _Recording();
    final c = goldenComparatorFor(isMacOS: true, real: real);
    expect(identical(c, real), isTrue);
    expect(skipsGoldenComparison(c), isFalse);
    expect(await c.compare(bytes, golden), isFalse);
  });

  test(
    'elsewhere comparison is skipped, announced once, update works',
    () async {
      final real = _Recording();
      final lines = <String>[];
      final c = goldenComparatorFor(
        isMacOS: false,
        real: real,
        log: lines.add,
        hostName: 'linux',
      );
      expect(skipsGoldenComparison(c), isTrue);
      expect(await c.compare(bytes, golden), isTrue);
      expect(await c.compare(bytes, golden), isTrue);
      expect(lines, [
        'goldens: comparison skipped on linux (recorded and checked on macOS)',
      ]);
      await c.update(golden, bytes);
      expect(real.updates, [golden]);
    },
  );
}
