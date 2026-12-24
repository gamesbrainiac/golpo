/// TEST ONLY X.509 certificates, minted at test time from the committed
/// throwaway RSA keys in `test/fixtures/tls/` (see `generate.sh` there for
/// why certificates are not committed). Minimal DER writing and RSA
/// PKCS#1 v1.5 signing with SHA-256; enough for loopback TLS servers and
/// nothing else. Never trust any of this outside tests.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';

/// The TEST ONLY TLS fixtures directory, from the package or the repo root.
Directory get tlsFixtures => [
  Directory('test/fixtures/tls'),
  Directory('../packages/golpo_plugin_host/test/fixtures/tls'),
  Directory('packages/golpo_plugin_host/test/fixtures/tls'),
].firstWhere((d) => d.existsSync());

/// The certificates one test run uses.
final class TestCertificates {
  TestCertificates._();

  static final TestCertificates instance = TestCertificates._();

  late final _caKey = _RsaKey.readPem(_fixture('test-only-ca.key'));
  late final _untrustedKey = _RsaKey.readPem(
    _fixture('test-only-untrusted-ca.key'),
  );
  late final _leafKey = _RsaKey.readPem(_fixture('test-only-leaf.key'));

  /// The leaf private key, PEM.
  late final List<int> leafKeyPem = _fixture('test-only-leaf.key');

  static final _caName = _name(
    'Golpo TEST ONLY CA - never trust outside tests',
  );
  static final _untrustedName = _name('Golpo TEST ONLY untrusted CA');

  /// The test CA certificate, PEM.
  late final List<int> caPem = _pem(
    _certificate(
      serial: 1,
      issuer: _caName,
      subject: _caName,
      subjectKey: _caKey,
      signer: _caKey,
      notBefore: _now.subtract(const Duration(days: 1)),
      notAfter: _now.add(const Duration(days: 30)),
      ca: true,
    ),
  );

  /// The certificate of the CA that signs [leafPem]`(untrusted: true)`,
  /// PEM: for tests that need a second, separately trusted CA (the
  /// development CA stand-in of `dev_hosts_test.dart`).
  late final List<int> untrustedCaPem = _pem(
    _certificate(
      serial: 3,
      issuer: _untrustedName,
      subject: _untrustedName,
      subjectKey: _untrustedKey,
      signer: _untrustedKey,
      notBefore: _now.subtract(const Duration(days: 1)),
      notAfter: _now.add(const Duration(days: 30)),
      ca: true,
    ),
  );

  /// A leaf certificate, PEM, for [hosts]: by the test CA, valid now
  /// (default), expired ([expired]) or issued by a CA nobody trusts
  /// ([untrusted]).
  List<int> leafPem(
    List<String> hosts, {
    bool expired = false,
    bool untrusted = false,
  }) => _pem(
    _certificate(
      serial: 2 + hosts.join().hashCode.abs() % 1000000,
      issuer: untrusted ? _untrustedName : _caName,
      subject: _name('TEST ONLY ${hosts.first}'),
      subjectKey: _leafKey,
      signer: untrusted ? _untrustedKey : _caKey,
      notBefore: expired
          ? _now.subtract(const Duration(days: 30))
          : _now.subtract(const Duration(hours: 1)),
      notAfter: expired
          ? _now.subtract(const Duration(days: 1))
          : _now.add(const Duration(days: 30)),
      hosts: hosts,
    ),
  );

  static final _now = DateTime.now().toUtc();

  static List<int> _fixture(String name) =>
      File('${tlsFixtures.path}/$name').readAsBytesSync();
}

List<int> _pem(List<int> der) {
  final b64 = base64.encode(der);
  final lines = [
    for (var i = 0; i < b64.length; i += 64)
      b64.substring(i, i + 64 < b64.length ? i + 64 : b64.length),
  ];
  return utf8.encode(
    '-----BEGIN CERTIFICATE-----\n${lines.join('\n')}\n'
    '-----END CERTIFICATE-----\n',
  );
}

List<int> _certificate({
  required int serial,
  required List<int> issuer,
  required List<int> subject,
  required _RsaKey subjectKey,
  required _RsaKey signer,
  required DateTime notBefore,
  required DateTime notAfter,
  bool ca = false,
  List<String> hosts = const [],
}) {
  final extensions = <List<int>>[
    _extension('2.5.29.19', critical: true, _seq([if (ca) _bool(true)])),
    _extension(
      '2.5.29.15',
      critical: true,
      // keyCertSign + cRLSign for the CA, digitalSignature +
      // keyEncipherment for a leaf.
      _bitString(ca ? [0x06] : [0xA0], unusedBits: ca ? 1 : 5),
    ),
    if (!ca) _extension('2.5.29.37', _seq([_oid('1.3.6.1.5.5.7.3.1')])),
    if (hosts.isNotEmpty)
      _extension(
        '2.5.29.17',
        _seq([for (final h in hosts) _tlv(0x82, ascii.encode(h))]),
      ),
  ];
  final tbs = _seq([
    _tlv(0xA0, _integer(BigInt.two)),
    _integer(BigInt.from(serial)),
    _sha256WithRsa,
    issuer,
    _seq([_time(notBefore), _time(notAfter)]),
    subject,
    subjectKey.publicKeyInfo,
    _tlv(0xA3, _seq(extensions)),
  ]);
  return _seq([tbs, _sha256WithRsa, _bitString(signer.sign(tbs))]);
}

final _sha256WithRsa = _seq([_oid('1.2.840.113549.1.1.11'), _null]);

List<int> _name(String commonName) => _seq([
  _tlv(0x31, _seq([_oid('2.5.4.3'), _tlv(0x0C, utf8.encode(commonName))])),
]);

List<int> _extension(String oid, List<int> value, {bool critical = false}) =>
    _seq([_oid(oid), if (critical) _bool(true), _tlv(0x04, value)]);

List<int> _time(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return _tlv(
    0x17,
    ascii.encode(
      '${two(t.year % 100)}${two(t.month)}${two(t.day)}'
      '${two(t.hour)}${two(t.minute)}${two(t.second)}Z',
    ),
  );
}

const _null = [0x05, 0x00];

List<int> _bool(bool v) => [0x01, 0x01, if (v) 0xFF else 0x00];

List<int> _seq(List<List<int>> items) =>
    _tlv(0x30, [for (final i in items) ...i]);

List<int> _bitString(List<int> bytes, {int unusedBits = 0}) =>
    _tlv(0x03, [unusedBits, ...bytes]);

List<int> _integer(BigInt v) {
  var bytes = _bytesOf(v);
  if (bytes.isEmpty || bytes.first & 0x80 != 0) bytes = [0, ...bytes];
  return _tlv(0x02, bytes);
}

List<int> _oid(String dotted) {
  final parts = dotted.split('.').map(int.parse).toList();
  final out = <int>[parts[0] * 40 + parts[1]];
  for (final p in parts.skip(2)) {
    final groups = <int>[p & 0x7F];
    for (var v = p >> 7; v > 0; v >>= 7) {
      groups.insert(0, (v & 0x7F) | 0x80);
    }
    out.addAll(groups);
  }
  return _tlv(0x06, out);
}

List<int> _tlv(int tag, List<int> content) {
  final n = content.length;
  final List<int> length;
  if (n < 0x80) {
    length = [n];
  } else {
    final bytes = <int>[];
    for (var v = n; v > 0; v >>= 8) {
      bytes.insert(0, v & 0xFF);
    }
    length = [0x80 | bytes.length, ...bytes];
  }
  return [tag, ...length, ...content];
}

List<int> _bytesOf(BigInt v) {
  final out = <int>[];
  for (var x = v; x > BigInt.zero; x >>= 8) {
    out.insert(0, (x & BigInt.from(0xFF)).toInt());
  }
  return out;
}

/// An RSA private key read from PKCS#8 PEM.
final class _RsaKey {
  _RsaKey(this.n, this.e, this.d);

  factory _RsaKey.readPem(List<int> pem) {
    final body = utf8
        .decode(pem)
        .split('\n')
        .where((l) => l.isNotEmpty && !l.startsWith('-----'))
        .join();
    final der = Uint8List.fromList(base64.decode(body));
    // PrivateKeyInfo { version, algorithm, OCTET STRING { RSAPrivateKey } }
    final info = _children(der, _content(der, 0));
    final octets = info[2];
    final rsaDer = der.sublist(octets.start, octets.end);
    // RSAPrivateKey { version, n, e, d, ... }
    final fields = _children(rsaDer, _content(rsaDer, 0));
    BigInt field(int i) => _readUnsigned(rsaDer, fields[i]);
    return _RsaKey(field(1), field(2), field(3));
  }

  final BigInt n;
  final BigInt e;
  final BigInt d;

  int get _length => (n.bitLength + 7) ~/ 8;

  List<int> get publicKeyInfo => _seq([
    _seq([_oid('1.2.840.113549.1.1.1'), _null]),
    _bitString(_seq([_integer(n), _integer(e)])),
  ]);

  /// RSASSA-PKCS1-v1_5 with SHA-256 over [message].
  List<int> sign(List<int> message) {
    final hash = const DartSha256().hashSync(message).bytes;
    final digestInfo = [
      0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, //
      0x03, 0x04, 0x02, 0x01, 0x05, 0x00, 0x04, 0x20, ...hash,
    ];
    final padding = _length - digestInfo.length - 3;
    final em = [0x00, 0x01, ...List.filled(padding, 0xFF), 0x00, ...digestInfo];
    var m = BigInt.zero;
    for (final b in em) {
      m = (m << 8) | BigInt.from(b);
    }
    final s = _bytesOf(m.modPow(d, n));
    return [...List.filled(_length - s.length, 0), ...s];
  }
}

typedef _Span = ({int start, int end});

/// The content span of the TLV at [offset].
_Span _content(List<int> der, int offset) {
  var i = offset + 1;
  var length = der[i++];
  if (length & 0x80 != 0) {
    final count = length & 0x7F;
    length = 0;
    for (var k = 0; k < count; k++) {
      length = (length << 8) | der[i++];
    }
  }
  return (start: i, end: i + length);
}

/// The content spans of the TLVs inside [span].
List<_Span> _children(List<int> der, _Span span) {
  final out = <_Span>[];
  var i = span.start;
  while (i < span.end) {
    final c = _content(der, i);
    out.add(c);
    i = c.end;
  }
  return out;
}

BigInt _readUnsigned(List<int> der, _Span span) {
  var v = BigInt.zero;
  for (var i = span.start; i < span.end; i++) {
    v = (v << 8) | BigInt.from(der[i]);
  }
  return v;
}
