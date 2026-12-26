/// Findings of the package fuzz test (`test/fuzz/package_fuzz_test.dart`,
/// add-plugin-runtime task 1.10, board PLG-110). An open finding is pinned here
/// by a test that asserts what the reader does TODAY; once it is fixed the test
/// is turned around into a refusal (the pattern of `package_corpus_test.dart`).
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/package_archive.dart';
import '../support/zip_builder.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('reader_findings_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  // Fixed by task 1.23 (PLG-123). dart:io's raw inflater does not say whether a
  // deflate stream ended, so a stream with its last byte cut off that still
  // gives the declared size and CRC-32 was accepted. More cases are in
  // deflate_end_test.dart.
  test('a deflate stream missing its last byte is refused', () async {
    final bundle = utf8.encode(bundleSource);
    final whole = deflateRaw(bundle);
    final cut = whole.sublist(0, whole.length - 1);
    expect(
      ZLibDecoder(raw: true).convert(cut),
      bundle,
      reason: 'the inflater alone does not notice',
    );
    final entries = [
      for (final e in packageEntries(bundle: bundle))
        if (e.name == 'plugin.js')
          ZipEntry('plugin.js', bundle, compressedData: cut)
        else
          e,
    ];
    final base = Directory('${tmp.path}/base')..createSync();
    await expectLater(
      ArchiveReader(stagingBase: base).readBytes(buildZip(entries)),
      throwsA(
        isA<PackageException>().having(
          (e) => e.error.code,
          'code',
          PackageErrorCode.packageUnreadable,
        ),
      ),
    );
    expect(base.listSync(), isEmpty);
  });
}
