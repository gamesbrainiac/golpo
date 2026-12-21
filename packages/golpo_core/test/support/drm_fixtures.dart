/// Fixtures of the DRM check tests (add-companion-texts task 1.6), built in
/// code like the hostile archive corpus: no real or protected book.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'epub_hostile_corpus.dart';
import 'zip_fixtures.dart';

const _encNs =
    'xmlns="urn:oasis:names:tc:opendocument:xmlns:container" '
    'xmlns:enc="http://www.w3.org/2001/04/xmlenc#"';

/// One `enc:EncryptedData` entry.
String encryptedData(String algorithm, String uri) =>
    '<enc:EncryptedData><enc:EncryptionMethod Algorithm="$algorithm"/>'
    '<enc:CipherData><enc:CipherReference URI="$uri"/></enc:CipherData>'
    '</enc:EncryptedData>';

/// An `encryption.xml` holding [entries] (each from [encryptedData]).
String encryptionXml(Iterable<String> entries, {String prolog = ''}) =>
    '<?xml version="1.0" encoding="UTF-8"?>$prolog'
    '<encryption $_encNs>${entries.join()}</encryption>';

/// A font-obfuscation-only `encryption.xml` (IDPF and Adobe).
String obfuscationOnlyXml() => encryptionXml([
  encryptedData('http://www.idpf.org/2008/embedding', 'OEBPS/fonts/a.otf'),
  encryptedData('http://ns.adobe.com/pdf/enc#RC', 'OEBPS/fonts/b.ttf'),
]);

/// An `encryption.xml` with an Adobe ADEPT style AES chapter entry.
String adeptXml() => encryptionXml([
  encryptedData(
    'http://www.w3.org/2001/04/xmlenc#aes128-cbc',
    'OEBPS/chapter1.xhtml',
  ),
]);

/// A minimal EPUB whose `META-INF/encryption.xml` holds [xml]. The fonts it
/// names are not in the archive (the guard skips fonts anyway).
Uint8List epubWithEncryptionXml(String xml) =>
    epubWithEncryptionBytes(utf8.encode(xml));

/// As [epubWithEncryptionXml] with raw bytes.
Uint8List epubWithEncryptionBytes(List<int> bytes) =>
    minimalEpub([ZipFixtureEntry('META-INF/encryption.xml', bytes)]);

/// A PalmDB file with a PalmDOC header marking [encryption]. [records]
/// record-list entries, record 0 at [record0] (default: right after the
/// list plus two pad bytes). [length] cuts the file.
Uint8List mobiFile({
  int encryption = 0,
  int records = 2,
  int? record0,
  int? length,

  /// Record 0 offset written in the header without moving record 0.
  int? declaredRecord0,
}) {
  final start = record0 ?? 78 + 8 * records + 2;
  final b = Uint8List(start + 16 + 64);
  final d = ByteData.sublistView(b);
  b.setRange(60, 68, 'BOOKMOBI'.codeUnits);
  d.setUint16(76, records);
  if (records > 0) d.setUint32(78, declaredRecord0 ?? start);
  d.setUint16(start, 2); // PalmDOC compression
  d.setUint32(start + 4, 1000); // text length
  d.setUint16(start + 8, 1); // text records
  d.setUint16(start + 10, 4096); // record size
  d.setUint16(start + 12, encryption);
  return length == null ? b : Uint8List.sublistView(b, 0, length);
}
