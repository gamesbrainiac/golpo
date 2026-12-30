import 'dart:math';

import 'package:golpo_bdd/plugin_package_fixture.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

String _cps(List<int> cps) => String.fromCharCodes(cps);

/// RFC 3492 section 7.1 sample strings (Unicode code points, Punycode).
final _rfc3492Samples = <String, (String, String)>{
  'A Arabic (Egyptian)': (
    _cps([
      0x0644, 0x064A, 0x0647, 0x0645, 0x0627, 0x0628, 0x062A, 0x0643, //
      0x0644, 0x0645, 0x0648, 0x0634, 0x0639, 0x0631, 0x0628, 0x064A, 0x061F,
    ]),
    'egbpdaj6bu4bxfgehfvwxn',
  ),
  'B Chinese (simplified)': (
    _cps([
      0x4ED6,
      0x4EEC,
      0x4E3A,
      0x4EC0,
      0x4E48,
      0x4E0D,
      0x8BF4,
      0x4E2D,
      0x6587,
    ]),
    'ihqwcrb4cv8a8dqg056pqjye',
  ),
  'C Chinese (traditional)': (
    _cps([
      0x4ED6,
      0x5011,
      0x7232,
      0x4EC0,
      0x9EBD,
      0x4E0D,
      0x8AAA,
      0x4E2D,
      0x6587,
    ]),
    'ihqwctvzc91f659drss3x8bo0yb',
  ),
  'D Czech': (
    'Pro${_cps([0x010D])}prost${_cps([0x011B])}nemluv${_cps([0x00ED])}'
        '${_cps([0x010D])}esky',
    'Proprostnemluvesky-uyb24dma41a',
  ),
  'E Hebrew': (
    _cps([
      0x05DC, 0x05DE, 0x05D4, 0x05D4, 0x05DD, 0x05E4, 0x05E9, 0x05D5, //
      0x05D8, 0x05DC, 0x05D0, 0x05DE, 0x05D3, 0x05D1, 0x05E8, 0x05D9, //
      0x05DD, 0x05E2, 0x05D1, 0x05E8, 0x05D9, 0x05EA,
    ]),
    '4dbcagdahymbxekheh6e0a7fei0b',
  ),
  'F Hindi (Devanagari)': (
    _cps([
      0x092F, 0x0939, 0x0932, 0x094B, 0x0917, 0x0939, 0x093F, 0x0928, //
      0x094D, 0x0926, 0x0940, 0x0915, 0x094D, 0x092F, 0x094B, 0x0902, //
      0x0928, 0x0939, 0x0940, 0x0902, 0x092C, 0x094B, 0x0932, 0x0938, //
      0x0915, 0x0924, 0x0947, 0x0939, 0x0948, 0x0902,
    ]),
    'i1baa7eci9glrd9b2ae1bj0hfcgg6iyaf8o0a1dig0cd',
  ),
  'G Japanese (kanji and hiragana)': (
    _cps([
      0x306A, 0x305C, 0x307F, 0x3093, 0x306A, 0x65E5, 0x672C, 0x8A9E, //
      0x3092, 0x8A71, 0x3057, 0x3066, 0x304F, 0x308C, 0x306A, 0x3044, //
      0x306E, 0x304B,
    ]),
    'n8jok5ay5dzabd5bym9f0cm5685rrjetr6pdxa',
  ),
  'I Russian (Cyrillic)': (
    _cps([
      0x043F, 0x043E, 0x0447, 0x0435, 0x043C, 0x0443, 0x0436, 0x0435, //
      0x043E, 0x043D, 0x0438, 0x043D, 0x0435, 0x0433, 0x043E, 0x0432, //
      0x043E, 0x0440, 0x044F, 0x0442, 0x043F, 0x043E, 0x0440, 0x0443, //
      0x0441, 0x0441, 0x043A, 0x0438,
    ]),
    'b1abfaaepdrnnbgefbadotcwatmq2g4l',
  ),
  'J Spanish': (
    'Porqu${_cps([0x00E9])}nopuedensimplementehablarenEspa'
        '${_cps([0x00F1])}ol',
    'PorqunopuedensimplementehablarenEspaol-fmd56a',
  ),
  'K Vietnamese': (
    _cps([
      0x0054, 0x1EA1, 0x0069, 0x0073, 0x0061, 0x006F, 0x0068, 0x1ECD, //
      0x006B, 0x0068, 0x00F4, 0x006E, 0x0067, 0x0074, 0x0068, 0x1EC3, //
      0x0063, 0x0068, 0x1EC9, 0x006E, 0x00F3, 0x0069, 0x0074, 0x0069, //
      0x1EBF, 0x006E, 0x0067, 0x0056, 0x0069, 0x1EC7, 0x0074,
    ]),
    'TisaohkhngthchnitingVit-kjcr8268qyxafd2f1b9g',
  ),
  'L 3nen B gumi kinpachi sensei': (
    _cps([0x33, 0x5E74, 0x42, 0x7D44, 0x91D1, 0x516B, 0x5148, 0x751F]),
    '3B-ww4c5e180e575a65lsy2b',
  ),
  'M amuro namie with SUPER MONKEYS': (
    '${_cps([0x5B89, 0x5BA4, 0x5948, 0x7F8E, 0x6075])}-with-SUPER-MONKEYS',
    '-with-SUPER-MONKEYS-pc58ag80a8qai00g7n9n',
  ),
  'N Hello Another Way': (
    'Hello-Another-Way-'
        '${_cps([0x305D, 0x308C, 0x305E, 0x308C, 0x306E, 0x5834, 0x6240])}',
    'Hello-Another-Way--fc4qua05auwb3674vfr0b',
  ),
  'O hitotsu yane no shita 2': (
    _cps([0x3072, 0x3068, 0x3064, 0x5C4B, 0x6839, 0x306E, 0x4E0B, 0x32]),
    '2-u9tlzr9756bt3uc0v',
  ),
  'P Maji de Koi suru 5 byou mae': (
    'Maji${_cps([0x3067])}Koi${_cps([0x3059, 0x308B])}5'
        '${_cps([0x79D2, 0x524D])}',
    'MajiKoi5-783gue6qz075azm5e',
  ),
  'Q pafii de runba': (
    '${_cps([0x30D1, 0x30D5, 0x30A3, 0x30FC])}de'
        '${_cps([0x30EB, 0x30F3, 0x30D0])}',
    'de-jg4avhby1noc0d',
  ),
  'R sono supiido de': (
    _cps([0x305D, 0x306E, 0x30B9, 0x30D4, 0x30FC, 0x30C9, 0x3067]),
    'd9juau41awczczp',
  ),
  'S -> \$1.00 <-': (r'-> $1.00 <-', r'-> $1.00 <--'),
};

DomainAllowlist _list(List<String> patterns) => DomainAllowlist.parse(patterns);

List<PackageError> _errors(List<String> patterns) =>
    DomainAllowlist.validate(patterns);

DomainPatternProblem? _problem(String pattern) {
  try {
    DomainPattern.parse(pattern);
    return null;
  } on DomainPatternException catch (e) {
    return e.problem;
  }
}

void main() {
  group('any website is for plugin manifests only', () {
    test('parse refuses it by default, so the app\'s own requests, sign-in '
        'and package hosts can never use it', () {
      for (final parse in [
        () => DomainPattern.parse('*'),
        () => DomainAllowlist.parse(['*']),
        () => DomainAllowlist.parse(['example.org', '*']),
      ]) {
        expect(
          parse,
          throwsA(
            isA<DomainPatternException>().having(
              (e) => e.problem,
              'problem',
              DomainPatternProblem.badWildcard,
            ),
          ),
        );
      }
    });

    test('namesHost ignores it', () {
      final list = DomainAllowlist.parse([
        '*',
        'mock-store.golpo.test',
        '*.archive.org',
      ], allowAnyHost: true);
      expect(list.allowsAnyHost, isTrue);
      expect(list.allowsHost('librivox.org'), isTrue);
      expect(list.namesHost('librivox.org'), isFalse);
      expect(list.namesHost('ia800.archive.org'), isTrue);
      expect(list.namesHost('MOCK-STORE.golpo.test.'), isTrue);
      expect(list.namesHost('127.0.0.1'), isFalse);
    });

    test('the message below API 1.3 names 1.3', () {
      final error = DomainAllowlist.validate([
        '*',
      ], apiVersion: const ApiVersion(1, 2)).single;
      expect(
        error.detail,
        '"*" (any public website) needs apiVersion 1.3 or later',
      );
    });
  });

  group('Punycode (RFC 3492 section 7.1 samples)', () {
    _rfc3492Samples.forEach((name, sample) {
      final (unicode, puny) = sample;
      test('$name encodes', () => expect(punycodeEncode(unicode), puny));
      test('$name decodes', () => expect(punycodeDecode(puny), unicode));
    });

    test('decoding accepts uppercase digits', () {
      expect(
        punycodeDecode('b1abfaaepdrnnbgefbaDotcwatmq2g4l'),
        _rfc3492Samples['I Russian (Cyrillic)']!.$1,
      );
    });

    test('invalid input fails instead of throwing', () {
      for (final bad in ['99999999999999', 'a-', '-a!', 'ü', 'zzzzzzzzzzzz']) {
        expect(() => punycodeDecode(bad), returnsNormally, reason: bad);
      }
      expect(punycodeDecode('ü'), isNull);
      expect(punycodeDecode('-a!'), isNull);
      expect(punycodeEncode(String.fromCharCode(0xD800)), isNull);
    });
  });

  group('host name normalisation', () {
    test('lowercases ASCII and strips exactly one trailing dot', () {
      expect(normalizeHostName('LibriVox.ORG'), 'librivox.org');
      expect(normalizeHostName('librivox.org.'), 'librivox.org');
      expect(normalizeHostName('librivox.org..'), isNull);
      expect(normalizeHostName('.librivox.org'), isNull);
      expect(normalizeHostName('a..b.org'), isNull);
      expect(normalizeHostName(''), isNull);
      expect(normalizeHostName('.'), isNull);
    });

    test('converts Unicode labels to A-labels', () {
      // Expected values from Node's WHATWG domainToASCII.
      const cases = {
        'bücher.example': 'xn--bcher-kva.example',
        'BÜCHER.example': null, // non-ASCII case is not folded: rejected
        'Bücher.Example': 'xn--bcher-kva.example',
        '食狮.中国': 'xn--85x722f.xn--fiqs8s',
        'münchen.de': 'xn--mnchen-3ya.de',
        'пример.рф': 'xn--e1afmkfd.xn--p1ai',
        'ελληνικά.gr': 'xn--hxargifdar.gr',
        '例え.テスト': 'xn--r8jz45g.xn--zckzah',
      };
      cases.forEach((input, expected) {
        expect(normalizeHostName(input), expected, reason: input);
      });
    });

    test('accepts only canonical A-labels', () {
      expect(
        normalizeHostName('XN--BCHER-KVA.example'),
        'xn--bcher-kva.example',
      );
      expect(
        normalizeHostName('xn--bcher-kva.example'),
        'xn--bcher-kva.example',
      );
      // Decodes to pure ASCII, invalid Punycode, reserved hyphens.
      expect(normalizeHostName('xn--abc-.example'), isNull);
      expect(normalizeHostName('xn--a.example'), isNull);
      expect(normalizeHostName('xn--!!.example'), isNull);
      expect(normalizeHostName('ab--cd.example'), isNull);
      // An A-label for a character outside the supported subset (fullwidth a).
      final fullwidth = 'xn--${punycodeEncode('ex\uFF41')}.example';
      expect(
        punycodeDecode(fullwidth.substring(4, fullwidth.indexOf('.'))),
        'ex\uFF41',
      );
      expect(normalizeHostName(fullwidth), isNull);
    });

    test('rejects UTS #46 mapped, deviation and joiner characters', () {
      for (final host in [
        'ｅｘａｍｐｌｅ.org', // fullwidth
        'example。org', // ideographic full stop
        'faß.de', // deviation
        'a‍b.org', // zero width joiner
        'a­b.org', // soft hyphen
        'Kelvin.org', // Kelvin sign
        '\u{1D41A}b.org', // mathematical bold a
        'ⓐb.org', // circled a
        '́ab.org', // leading combining mark
        'a·b.org', // CONTEXTO middle dot
      ]) {
        expect(normalizeHostName(host), isNull, reason: host);
      }
    });

    test('enforces LDH and length limits', () {
      expect(normalizeHostName('-a.org'), isNull);
      expect(normalizeHostName('a-.org'), isNull);
      expect(normalizeHostName('a_b.org'), isNull);
      expect(normalizeHostName('${'a' * 63}.org'), '${'a' * 63}.org');
      expect(normalizeHostName('${'a' * 64}.org'), isNull);
      final long = List.filled(4, 'a' * 61).join('.'); // 247
      expect(normalizeHostName('$long.abcde'), '$long.abcde'); // 253
      expect(normalizeHostName('$long.abcdef'), isNull); // 254
      // A U-label whose A-label exceeds 63 octets.
      final cjk = String.fromCharCodes([
        for (var i = 0; i < 30; i++) 0x4E00 + i * 677,
      ]);
      expect(punycodeEncode(cjk)!.length, greaterThan(59));
      expect(normalizeHostName('$cjk.org'), isNull);
    });

    test('rejects every IP literal form a URL parser accepts', () {
      for (final host in [
        '192.168.1.10',
        '127.0.0.1',
        '2130706433',
        '0x7f.1',
        '0x7F000001',
        '0177.0.0.1',
        '127.1',
        '1.2.3.4.',
        '0x',
        '::1',
        '[::1]',
        '[2001:db8::1]',
        '::ffff:127.0.0.1',
      ]) {
        expect(normalizeHostName(host), isNull, reason: host);
        expect(looksLikeIpLiteral(host), isTrue, reason: host);
      }
      expect(looksLikeIpLiteral('example.org'), isFalse);
      expect(looksLikeIpLiteral('example.org:443'), isFalse);
      expect(normalizeHostName('1.example.org'), '1.example.org');
    });

    test('rejects URL delimiters, escapes and whitespace', () {
      for (final host in [
        'example.org:443',
        'example.org/',
        'user@example.org',
        'example.org?',
        'example.org#',
        'example%2eorg',
        r'example.org\evil',
        'exa mple.org',
        'example.org\u0000',
        '*.example.org',
      ]) {
        expect(normalizeHostName(host), isNull, reason: host);
      }
    });
  });

  group('pattern grammar', () {
    test(
      'exact and single-level wildcard hosts are accepted and normalised',
      () {
        final list = _list([
          'librivox.org',
          '*.archive.org',
          'Bücher.Example.',
        ]);
        expect(list.patterns, [
          'librivox.org',
          '*.archive.org',
          'xn--bcher-kva.example',
        ]);
      },
    );

    test('an empty list is valid and allows nothing', () {
      final list = _list([]);
      expect(list.patterns, isEmpty);
      expect(list.allowsHost('librivox.org'), isFalse);
      expect(_errors([]), isEmpty);
    });

    const rejected = <String, DomainPatternProblem>{
      '': DomainPatternProblem.empty,
      'https://librivox.org': DomainPatternProblem.notHostName,
      'librivox.org:443': DomainPatternProblem.notHostName,
      'librivox.org/api': DomainPatternProblem.notHostName,
      'user@librivox.org': DomainPatternProblem.notHostName,
      'librivox.org?x': DomainPatternProblem.notHostName,
      ' librivox.org': DomainPatternProblem.notHostName,
      'libri%76ox.org': DomainPatternProblem.notHostName,
      r'librivox.org\': DomainPatternProblem.notHostName,
      '192.168.1.10': DomainPatternProblem.ipLiteral,
      '2130706433': DomainPatternProblem.ipLiteral,
      '0x7f.1': DomainPatternProblem.ipLiteral,
      '0177.0.0.1': DomainPatternProblem.ipLiteral,
      '127.1': DomainPatternProblem.ipLiteral,
      '[::1]': DomainPatternProblem.ipLiteral,
      '::1': DomainPatternProblem.ipLiteral,
      '*.10.0.0.1': DomainPatternProblem.ipLiteral,
      'localhost': DomainPatternProblem.localName,
      'api.localhost': DomainPatternProblem.localName,
      '*.localhost': DomainPatternProblem.localName,
      'printer.local': DomainPatternProblem.localName,
      'db.internal': DomainPatternProblem.localName,
      'x.home.arpa': DomainPatternProblem.localName,
      'abc.onion': DomainPatternProblem.localName,
      'site.invalid': DomainPatternProblem.localName,
      'intranet': DomainPatternProblem.localName,
      'myhost': DomainPatternProblem.singleLabel,
      'com': DomainPatternProblem.singleLabel,
      'co.uk': DomainPatternProblem.publicSuffix,
      'github.io': DomainPatternProblem.publicSuffix,
      '*': DomainPatternProblem.badWildcard,
      '*.com': DomainPatternProblem.wildcardOnPublicSuffix,
      '*.co.uk': DomainPatternProblem.wildcardOnPublicSuffix,
      '*.github.io': DomainPatternProblem.wildcardOnPublicSuffix,
      '*.test': DomainPatternProblem.wildcardOnPublicSuffix,
      '*.中国': DomainPatternProblem.wildcardOnPublicSuffix,
      '*.*.example.org': DomainPatternProblem.badWildcard,
      'a.*.example.org': DomainPatternProblem.badWildcard,
      '*example.org': DomainPatternProblem.badWildcard,
      '**.example.org': DomainPatternProblem.badWildcard,
      'example.*': DomainPatternProblem.badWildcard,
      '-bad.example.org': DomainPatternProblem.invalidHostName,
      'exa_mple.org': DomainPatternProblem.invalidHostName,
      'ｅｘａｍｐｌｅ.org': DomainPatternProblem.invalidHostName,
    };
    rejected.forEach((pattern, problem) {
      test('rejects "$pattern" ($problem)', () {
        expect(_problem(pattern), problem);
        final errors = _errors([pattern]);
        expect(errors, hasLength(1));
        expect(errors.single.code, PackageErrorCode.manifestInvalidPermission);
        expect(errors.single.field, 'permissions.network[0]');
        expect(errors.single.value, pattern);
      });
    });

    test('hosts under the PRIVATE section and .test are accepted', () {
      expect(_problem('alice.github.io'), isNull);
      expect(_problem('*.alice.github.io'), isNull);
      expect(_problem('*.mockstore.test'), isNull);
      expect(_problem('www.ck'), isNull); // exception rule
      expect(_problem('*.www.ck'), isNull);
      expect(_problem('other.ck'), DomainPatternProblem.publicSuffix);
    });

    test('every bad entry is reported in one pass, by index', () {
      final errors = _errors([
        'librivox.org',
        '*.com',
        'localhost',
        'LIBRIVOX.org.',
        '10.0.0.1',
      ]);
      expect(errors.map((e) => e.field), [
        'permissions.network[1]',
        'permissions.network[2]',
        'permissions.network[3]', // duplicate after normalisation
        'permissions.network[4]',
      ]);
      expect(
        errors.every(
          (e) => e.code == PackageErrorCode.manifestInvalidPermission,
        ),
        isTrue,
      );
    });

    test('more than the maximum number of entries is rejected', () {
      final ok = [for (var i = 0; i < 64; i++) 'h$i.example.org'];
      expect(_errors(ok), isEmpty);
      final tooMany = [...ok, 'h64.example.org'];
      final errors = _errors(tooMany);
      expect(errors.single.field, 'permissions.network');
      expect(() => _list(tooMany), throwsArgumentError);
    });

    test('parse throws on the first bad entry', () {
      expect(
        () => _list(['ok.example.org', '*.com']),
        throwsA(isA<DomainPatternException>()),
      );
    });
  });

  group('host matching', () {
    final list = _list([
      'librivox.org',
      '*.archive.org',
      'bücher.example',
      'xn--85x722f.xn--fiqs8s',
    ]);

    test('exact hosts match only themselves', () {
      expect(list.allowsHost('librivox.org'), isTrue);
      expect(list.allowsHost('www.librivox.org'), isFalse);
      expect(list.allowsHost('ibrivox.org'), isFalse);
    });

    test('case and one trailing dot do not matter', () {
      expect(list.allowsHost('LibriVox.ORG'), isTrue);
      expect(list.allowsHost('librivox.org.'), isTrue);
      expect(list.allowsHost('librivox.org..'), isFalse);
    });

    test('a wildcard matches exactly one label and not the apex', () {
      expect(list.allowsHost('ia800.archive.org'), isTrue);
      expect(list.allowsHost('IA800.Archive.org.'), isTrue);
      expect(list.allowsHost('archive.org'), isFalse);
      expect(list.allowsHost('a.b.archive.org'), isFalse);
      expect(list.allowsHost('.archive.org'), isFalse);
    });

    test('IDN hosts match their A-label patterns and vice versa', () {
      expect(list.allowsHost('xn--bcher-kva.example'), isTrue);
      expect(list.allowsHost('bücher.example'), isTrue);
      expect(list.allowsHost('食狮.中国'), isTrue);
      expect(list.allowsHost('xn--85x722f.xn--fiqs8s'), isTrue);
      expect(list.allowsHost('bucher.example'), isFalse);
    });

    test('lookalike and suffix attacks fail', () {
      for (final host in [
        'librivox.org.evil.com',
        'evillibrivox.org',
        'librivox.org@evil.com',
        'evil.com@librivox.org',
        'librivox.org%2eevil.com',
        'librivox.orgevil.com',
        'archive.org.evil.com',
        'x.archive.org.evil.com',
        'xarchive.org',
        'ｌｉｂｒｉｖｏｘ.org',
        'librivox。org',
        'librivox.org:443',
        '',
        '*.archive.org',
      ]) {
        expect(list.allowsHost(host), isFalse, reason: host);
      }
    });

    test('IP literals never match', () {
      final ipList = _list(['*.example.org']);
      for (final host in [
        '127.0.0.1',
        '2130706433',
        '0x7f.1',
        '::1',
        '[::1]',
      ]) {
        expect(ipList.allowsHost(host), isFalse, reason: host);
      }
    });
  });

  group('URI matching', () {
    final list = _list(['example.org', '*.cdn.example.org', 'bücher.example']);

    test('HTTPS on the default port with an allowed host', () {
      expect(list.allowsUri(Uri.parse('https://example.org/path?q=1')), isTrue);
      expect(list.allowsUri(Uri.parse('https://EXAMPLE.org:443/')), isTrue);
      expect(list.allowsUri(Uri.parse('https://example.org./')), isTrue);
      expect(
        list.allowsUri(Uri.parse('https://a.cdn.example.org/f.mp3')),
        isTrue,
      );
    });

    test('other schemes, ports, userinfo and empty hosts fail', () {
      for (final url in [
        'http://example.org/',
        'HTTP://example.org/',
        'wss://example.org/',
        'ftp://example.org/',
        'https://example.org:8443/',
        'https://example.org:80/',
        'https://user@example.org/',
        'https://user:pw@example.org/',
        'https:example.org',
        'https:///example.org',
        '//example.org/',
        'example.org',
      ]) {
        expect(list.allowsUri(Uri.parse(url)), isFalse, reason: url);
        expect(list.allowsUrl(url), isFalse, reason: url);
      }
    });

    test('lookalike, backslash and percent-encoding tricks fail', () {
      for (final url in [
        'https://example.org.evil.com/',
        'https://evilexample.org/',
        'https://example.org@evil.com/',
        'https://evil.com@example.org/',
        'https://example.org%2eevil.com/',
        'https://example.org%00.evil.com/',
        'https://example.org%2f@evil.com/',
        'https://evil.com%40example.org/',
        'https://evil.com%2fexample.org/',
        'https://example.org:443@evil.com/',
        'https://ex%61mple.org%2e./', // decodes to example.org.. (two dots)
        'https://[::1]/',
        'https://127.0.0.1/',
        'https://2130706433/',
        'https://0x7f.1/',
      ]) {
        final uri = Uri.tryParse(url);
        if (uri != null) {
          expect(list.allowsUri(uri), isFalse, reason: url);
        }
        expect(list.allowsUrl(url), isFalse, reason: url);
      }
    });

    test('backslashes, whitespace and control characters in URL text fail', () {
      for (final url in [
        r'https://example.org\@evil.com/',
        r'https://evil.com\@example.org/',
        r'https:\\example.org/',
        'https://example.org/ x',
        ' https://example.org/',
        'https://example.org/\n',
        'https://exa\tmple.org/',
      ]) {
        expect(list.allowsUrl(url), isFalse, reason: url);
      }
      expect(list.allowsUrl('not a url at all %'), isFalse);
    });

    test('percent-encoded and Unicode hosts are checked decoded', () {
      // Dart keeps a non-ASCII host percent-encoded; it is decoded once.
      expect(list.allowsUri(Uri.parse('https://bücher.example/')), isTrue);
      expect(list.allowsUri(Uri.parse('https://b%C3%BCcher.example/')), isTrue);
      expect(
        list.allowsUri(Uri.parse('https://xn--bcher-kva.example/')),
        isTrue,
      );
      expect(list.allowsUri(Uri.parse('https://ex%61mple.org/')), isTrue);
      expect(list.allowsUri(Uri.parse('https://b%C3cher.example/')), isFalse);
    });

    test('checkedUri hands back the normalised host to connect to', () {
      expect(
        list.checkedUri(Uri.parse('https://B%C3%BCcher.Example./a?b=1')),
        Uri.parse('https://xn--bcher-kva.example/a?b=1'),
      );
      expect(list.checkedUri(Uri.parse('https://evil.com/')), isNull);
    });

    test('allowsUri is never true for a host allowsHost refuses', () {
      final random = Random(1104);
      const pieces = [
        'example.org',
        'cdn',
        'a',
        'evil.com',
        '.',
        '..',
        '@',
        ':',
        '443',
        ':8443',
        '%2e',
        '%40',
        '%2f',
        '%00',
        '%C3%BC',
        'ü',
        '\\',
        '/',
        '?',
        '#',
        '[',
        ']',
        '::1',
        '127.0.0.1',
        '0x7f',
        'xn--bcher-kva',
        'b',
        'cher',
        'example',
        ' ',
        'EXAMPLE',
        '-',
        '*',
        'user',
        'https://',
        'http://',
        '',
        '。',
        'ｅ',
      ];
      var allowedCount = 0;
      for (var i = 0; i < 20000; i++) {
        final n = 1 + random.nextInt(6);
        final authority = [
          for (var j = 0; j < n; j++) pieces[random.nextInt(pieces.length)],
        ].join();
        final text = random.nextInt(4) == 0
            ? authority
            : 'https://$authority/p';
        final uri = Uri.tryParse(text);
        if (uri == null) {
          expect(list.allowsUrl(text), isFalse, reason: text);
          continue;
        }
        if (list.allowsUri(uri)) {
          allowedCount++;
          final checked = list.checkedUri(uri)!;
          expect(list.allowsHost(checked.host), isTrue, reason: text);
          expect(uri.scheme, 'https', reason: text);
          expect(uri.userInfo, isEmpty, reason: text);
        }
        if (list.allowsUrl(text)) {
          expect(list.allowsUri(uri), isTrue, reason: text);
        }
      }
      // The generator does reach allowed URIs, so the property is not vacuous.
      expect(allowedCount, greaterThan(0));
    });
  });

  group('manifest validation', () {
    Map<String, Object?> withNetwork(List<Object?> network) {
      final json = PluginPackageFixture.valid().manifestJson();
      final permissions = {
        ...json['permissions']! as Map<String, Object?>,
        'network': network,
      };
      return PluginPackageFixture.valid().withManifest({
        'permissions': permissions,
      }).manifestJson();
    }

    test('valid network permissions pass and build the allowlist', () {
      final result = validateManifest(
        withNetwork(['librivox.org', '*.archive.org']),
      );
      expect(result.errors, isEmpty);
      expect(DomainAllowlist.fromManifest(result.manifest!).patterns, [
        'librivox.org',
        '*.archive.org',
      ]);
    });

    test('bad entries fail with manifest.invalid-permission naming them', () {
      final result = validateManifest(withNetwork(['*.com', '192.168.1.10']));
      expect(result.manifest, isNull);
      expect(result.errors.map((e) => (e.codeName, e.field, e.value)), [
        ('manifest.invalid-permission', 'permissions.network[0]', '*.com'),
        (
          'manifest.invalid-permission',
          'permissions.network[1]',
          '192.168.1.10',
        ),
      ]);
    });

    test('the validator is one of the default validators', () {
      expect(
        defaultManifestValidators.whereType<NetworkPermissionValidator>(),
        hasLength(1),
      );
    });
  });

  group('withAnyHost, the choice of the user (allow-any-host D12)', () {
    test('adds any website and keeps the named ones', () {
      final list = _list(['example.org', '*.store.test']).withAnyHost();
      expect(list.patterns, ['example.org', '*.store.test', '*']);
      expect(list.allowsHost('x7.cdn-of-the-day.net'), isTrue);
      expect(list.namesHost('x7.cdn-of-the-day.net'), isFalse);
      expect(list.allowsHost('a.store.test'), isTrue);
      for (final url in [
        'http://example.org/',
        'https://93.184.215.14/',
        'https://localhost/',
        'https://router.lan/',
        'https://other.test/',
        'https://example.org:8443/',
      ]) {
        expect(list.allowsUrl(url), isFalse, reason: url);
      }
    });

    test('changes nothing for a list with it, or with nothing', () {
      final any = DomainAllowlist.parse(['*'], allowAnyHost: true);
      expect(any.withAnyHost(), same(any));
      expect(DomainAllowlist.none.withAnyHost().isEmpty, isTrue);
    });

    test('a full list stays within what the engines accept and loses no '
        'website', () {
      final names = [
        for (var i = 0; i < DomainAllowlist.maxPatterns - 1; i++)
          'h$i.example.org',
        'store.test',
      ];
      final list = _list(names).withAnyHost();
      expect(list.patterns, hasLength(DomainAllowlist.maxPatterns));
      expect(list.allowsAnyHost, isTrue);
      for (final name in names) {
        expect(list.allowsHost(name), isTrue, reason: name);
      }
      expect(list.namesHost('store.test'), isTrue);
    });
  });
}
