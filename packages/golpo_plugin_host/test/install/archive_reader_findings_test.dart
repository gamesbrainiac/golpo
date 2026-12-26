/// Findings of the package fuzz test (`test/fuzz/package_fuzz_test.dart`,
/// add-plugin-runtime task 1.10, board PLG-110) that are reported and not
/// fixed. Each test asserts what the reader does TODAY, so it fails, and must
/// be turned around into a refusal, once the finding is fixed (the pattern of
/// `package_corpus_test.dart`).
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/package_archive.dart';
import '../support/zip_builder.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('reader_findings_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  // FINDING (PLG-110): dart:io's raw inflater does not say whether a deflate
  // stream ended. A stream with its last byte cut off, which still produces
  // every byte of the declared size and the right CRC-32, is accepted, although
  // the reader's documentation says a corrupt deflate stream is refused with
  // package.unreadable. The content staged is exactly the content of the whole
  // stream, so no hash, signature or limit can be bypassed; strictness only.
  // Fixing it needs an inflater that reports the end of stream (a code change
  // to the reader, not a one-line check).
  test(
    'FINDING: a deflate stream missing its last byte is still accepted',
    () async {
      final bundle = utf8.encode(bundleSource);
      final whole = deflateRaw(bundle);
      final entries = [
        for (final e in packageEntries(bundle: bundle))
          if (e.name == 'plugin.js')
            ZipEntry(
              'plugin.js',
              bundle,
              compressedData: whole.sublist(0, whole.length - 1),
            )
          else
            e,
      ];
      final base = Directory('${tmp.path}/base')..createSync();
      final staged = await ArchiveReader(stagingBase: base)
          .readBytes(buildZip(entries));
      expect(File(staged.bundle.path).readAsStringSync(), bundleSource);
      await staged.discard();
    },
  );
}
