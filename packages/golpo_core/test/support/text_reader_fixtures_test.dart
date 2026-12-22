import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import 'text_reader_fixtures.dart';

void main() {
  test('the sample EPUBs are zip archives with a stored mimetype first', () {
    for (final bytes in [
      sampleEpub2(),
      sampleEpub3(),
      epubWithNavEntries(24),
      fixedLayoutEpub(),
      floatingStylesEpub(),
      scriptedEpub(),
    ]) {
      expect(bytes.length, lessThan(16 * 1024));
      expect(String.fromCharCodes(bytes.sublist(0, 4)), 'PK\u0003\u0004');
      expect(String.fromCharCodes(bytes.sublist(30, 38)), 'mimetype');
    }
  });

  test('the sample MOBI has the BOOKMOBI type and its compression value', () {
    final mobi = sampleMobi();
    expect(String.fromCharCodes(mobi.sublist(60, 68)), 'BOOKMOBI');
    final bad = sampleMobi(compression: unsupportedMobiCompression);
    expect(bad.length, mobi.length);
    expect(bad.sublist(78 + 2 * 8 + 2).length, greaterThan(200));
  });

  test('the TXT samples have the shapes the scenarios name', () {
    expect(
      RegExp(
        r'^CHAPTER [IVXL]+\.$',
        multiLine: true,
      ).allMatches(chapterHeadingsTxt()).length,
      27,
    );
    expect(chapterHeadingsTxt(), contains('CHAPTER XXVII.'));
    expect(hardWrappedTxt().split('\n').every((l) => l.length <= 72), isTrue);
    expect(noHeadingsTxt(), isNot(contains('CHAPTER')));
    final dir = Directory(
      '${findRepoRoot().path}/packages/golpo_core/test/fixtures/text_reader',
    );
    expect(
      utf8.decode(File('${dir.path}/harbour-lights.txt').readAsBytesSync()),
      contains('*** START OF THIS PROJECT GUTENBERG EBOOK'),
    );
  });
}
