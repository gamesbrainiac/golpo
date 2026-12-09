import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/src/plugins/psl/public_suffix_list.g.dart';
import 'package:test/test.dart';

/// `checkPublicSuffix` vectors from the list's own test file
/// (https://github.com/publicsuffix/list/blob/main/tests/test_psl.txt,
/// dedicated to the public domain under CC0), checked against the pinned
/// snapshot. The `null` input vector does not apply (the API takes a
/// non-null String) and the commented-out `.local` vectors are not part of
/// the official set. Expected values are registrable domains; IDN results
/// are compared in normalised (A-label) form, which is what this library
/// returns.
const _officialVectors = <(String, String?)>[
  // Mixed case.
  ('COM', null),
  ('example.COM', 'example.com'),
  ('WwW.example.COM', 'example.com'),
  // Leading dot.
  ('.com', null),
  ('.example', null),
  ('.example.com', null),
  ('.example.example', null),
  // Unlisted TLD.
  ('example', null),
  ('example.example', 'example.example'),
  ('b.example.example', 'example.example'),
  ('a.b.example.example', 'example.example'),
  // TLD with only 1 rule.
  ('biz', null),
  ('domain.biz', 'domain.biz'),
  ('b.domain.biz', 'domain.biz'),
  ('a.b.domain.biz', 'domain.biz'),
  // TLD with some 2-level rules.
  ('com', null),
  ('example.com', 'example.com'),
  ('b.example.com', 'example.com'),
  ('a.b.example.com', 'example.com'),
  ('uk.com', null),
  ('example.uk.com', 'example.uk.com'),
  ('b.example.uk.com', 'example.uk.com'),
  ('a.b.example.uk.com', 'example.uk.com'),
  ('test.ac', 'test.ac'),
  // TLD with only 1 (wildcard) rule.
  ('mm', null),
  ('c.mm', null),
  ('b.c.mm', 'b.c.mm'),
  ('a.b.c.mm', 'b.c.mm'),
  // More complex TLD.
  ('jp', null),
  ('test.jp', 'test.jp'),
  ('www.test.jp', 'test.jp'),
  ('ac.jp', null),
  ('test.ac.jp', 'test.ac.jp'),
  ('www.test.ac.jp', 'test.ac.jp'),
  ('kyoto.jp', null),
  ('test.kyoto.jp', 'test.kyoto.jp'),
  ('ide.kyoto.jp', null),
  ('b.ide.kyoto.jp', 'b.ide.kyoto.jp'),
  ('a.b.ide.kyoto.jp', 'b.ide.kyoto.jp'),
  ('c.kobe.jp', null),
  ('b.c.kobe.jp', 'b.c.kobe.jp'),
  ('a.b.c.kobe.jp', 'b.c.kobe.jp'),
  ('city.kobe.jp', 'city.kobe.jp'),
  ('www.city.kobe.jp', 'city.kobe.jp'),
  // TLD with a wildcard rule and exceptions.
  ('ck', null),
  ('test.ck', null),
  ('b.test.ck', 'b.test.ck'),
  ('a.b.test.ck', 'b.test.ck'),
  ('www.ck', 'www.ck'),
  ('www.www.ck', 'www.ck'),
  // US K12.
  ('us', null),
  ('test.us', 'test.us'),
  ('www.test.us', 'test.us'),
  ('ak.us', null),
  ('test.ak.us', 'test.ak.us'),
  ('www.test.ak.us', 'test.ak.us'),
  ('k12.ak.us', null),
  ('test.k12.ak.us', 'test.k12.ak.us'),
  ('www.test.k12.ak.us', 'test.k12.ak.us'),
  // IDN labels.
  ('食狮.com.cn', '食狮.com.cn'),
  ('食狮.公司.cn', '食狮.公司.cn'),
  ('www.食狮.公司.cn', '食狮.公司.cn'),
  ('shishi.公司.cn', 'shishi.公司.cn'),
  ('公司.cn', null),
  ('食狮.中国', '食狮.中国'),
  ('www.食狮.中国', '食狮.中国'),
  ('shishi.中国', 'shishi.中国'),
  ('中国', null),
  // Same as above, but punycoded.
  ('xn--85x722f.com.cn', 'xn--85x722f.com.cn'),
  ('xn--85x722f.xn--55qx5d.cn', 'xn--85x722f.xn--55qx5d.cn'),
  ('www.xn--85x722f.xn--55qx5d.cn', 'xn--85x722f.xn--55qx5d.cn'),
  ('shishi.xn--55qx5d.cn', 'shishi.xn--55qx5d.cn'),
  ('xn--55qx5d.cn', null),
  ('xn--85x722f.xn--fiqs8s', 'xn--85x722f.xn--fiqs8s'),
  ('www.xn--85x722f.xn--fiqs8s', 'xn--85x722f.xn--fiqs8s'),
  ('shishi.xn--fiqs8s', 'shishi.xn--fiqs8s'),
  ('xn--fiqs8s', null),
];

Iterable<String> _ruleLines(String data) =>
    data.split('\n').where((l) => l.isNotEmpty);

void main() {
  group('official checkPublicSuffix vectors', () {
    for (final (input, expected) in _officialVectors) {
      test('$input -> $expected', () {
        expect(
          registrableDomain(input),
          expected == null ? isNull : normalizeHostName(expected),
        );
      });
    }
  });

  group('snapshot', () {
    test('records its source, date and SHA-256', () {
      expect(
        PublicSuffixSnapshot.source,
        'https://publicsuffix.org/list/public_suffix_list.dat',
      );
      expect(
        PublicSuffixSnapshot.date,
        matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')),
      );
      expect(PublicSuffixSnapshot.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
    });

    test('has both sections with a plausible number of rules', () {
      int count(String data) =>
          _ruleLines(data).where((l) => !l.startsWith('.')).length;
      expect(count(pslIcannRules), greaterThan(5000));
      expect(count(pslPrivateRules), greaterThan(1000));
    });

    test('is plain ASCII: IDN rules are stored as A-labels', () {
      for (final data in [pslIcannRules, pslPrivateRules]) {
        expect(data.codeUnits.every((c) => c < 0x80), isTrue);
      }
    });

    test('every A-label in it round-trips through the Dart Punycode codec', () {
      // The generator encoded these with Node's WHATWG domainToASCII, an
      // independent implementation, so this cross-checks both directions.
      final aLabels = <String>{
        for (final data in [pslIcannRules, pslPrivateRules])
          for (final line in _ruleLines(data))
            for (final label
                in line.replaceAll(RegExp(r'^[.!*]+'), '').split('.'))
              if (label.startsWith('xn--')) label,
      };
      expect(aLabels.length, greaterThan(100));
      for (final label in aLabels) {
        final unicode = punycodeDecode(label.substring(4));
        expect(unicode, isNotNull, reason: label);
        expect(punycodeEncode(unicode!), label.substring(4), reason: label);
        expect(toULabel(label), unicode, reason: label);
        expect(normalizeHostName(unicode), label, reason: label);
      }
    });
  });

  group('sections and rule kinds', () {
    test('ICANN suffixes', () {
      for (final s in ['com', 'org', 'co.uk', 'ac.jp', 'xn--fiqs8s', '中国']) {
        expect(isPublicSuffix(s), isTrue, reason: s);
      }
    });

    test('PRIVATE suffixes count too', () {
      for (final s in ['github.io', 'blogspot.com', 'herokuapp.com']) {
        expect(isPublicSuffix(s), isTrue, reason: s);
      }
      expect(registrableDomain('alice.github.io'), 'alice.github.io');
      expect(registrableDomain('www.alice.github.io'), 'alice.github.io');
    });

    test('wildcard *.ck with exception !www.ck', () {
      expect(publicSuffix('anything.ck'), 'anything.ck');
      expect(publicSuffix('a.anything.ck'), 'anything.ck');
      expect(publicSuffix('www.ck'), 'ck');
      expect(publicSuffix('a.www.ck'), 'ck');
      expect(isPublicSuffix('www.ck'), isFalse);
      expect(isPublicSuffix('other.ck'), isTrue);
    });

    test('unlisted top-level labels fall back to the default * rule', () {
      expect(publicSuffix('mockstore.test'), 'test');
      expect(registrableDomain('login.mockstore.test'), 'mockstore.test');
    });

    test('input is normalised the same way as everywhere else', () {
      expect(registrableDomain('WWW.Example.ORG.'), 'example.org');
      expect(registrableDomain('example.org..'), isNull);
      expect(registrableDomain('192.168.1.10'), isNull);
      expect(publicSuffix('a b.com'), isNull);
      expect(isPublicSuffix(''), isFalse);
    });
  });
}
