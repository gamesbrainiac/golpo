import 'dart:convert';
import 'dart:math';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

final _allowlist = DomainAllowlist.parse([
  'librivox.org',
  '*.archive.org',
  'cdn.store.example',
]);
final _now = DateTime.utc(2026, 12, 10, 12);
final _context = ContractContext(allowlist: _allowlist, now: _now);

const _gb = ContractLimits.maxDownloadBytes;

/// Canonical base64 of [n] bytes counting up from [start].
String _b64(int n, [int start = 1]) =>
    base64.encode([for (var i = 0; i < n; i++) (start + i) & 0xFF]);

List<int> _bytes(int n, [int start = 1]) => [
  for (var i = 0; i < n; i++) (start + i) & 0xFF,
];

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

String _rep(int n, [String c = 'a']) => List.filled(n, c).join();

Map<String, Object?> _file(int i, [Map<String, Object?> extra = const {}]) => {
  'url': 'https://ia800.archive.org/b/$i.mp3',
  'sizeBytes': 1000 + i,
  'mimeType': 'audio/mpeg',
  ...extra,
};

Map<String, Object?> _gcmKey([Map<String, Object?> extra = const {}]) => {
  'scheme': 'aes-256-gcm',
  'key': _b64(32),
  'iv': _b64(12, 100),
  ...extra,
};

ContractResult<DownloadDescriptor> _validate(Object? json) =>
    validateDownloadDescriptor(json, _context);

ContractResult<DownloadDescriptor> _withFile(Map<String, Object?> file) =>
    _validate({
      'files': [file],
    });

ContractResult<DownloadDescriptor> _withKey(
  Object? key, [
  List<Object?>? files,
]) => _validate({
  'files': files ?? [_file(0)],
  'contentKey': key,
});

DownloadDescriptor _accepted(ContractResult<DownloadDescriptor> r) {
  expect(r, isA<ContractAccepted<DownloadDescriptor>>(), reason: '$r');
  return (r as ContractAccepted<DownloadDescriptor>).value;
}

ContractRejection _rejected(ContractResult<DownloadDescriptor> r) {
  expect(r, isA<ContractRejected<DownloadDescriptor>>(), reason: '$r');
  return (r as ContractRejected<DownloadDescriptor>).rejection;
}

void _expectRejected(
  ContractResult<DownloadDescriptor> r,
  ContractReason reason,
  String path, {
  String fault = 'invalid-descriptor',
}) {
  final rejection = _rejected(r);
  expect(rejection.reason, reason, reason: rejection.message);
  expect(rejection.path, path);
  expect(rejection.faultReason, fault);
}

String _show(Object? v) => '$v'.replaceAll('\n', r'\n').replaceAll('\r', r'\r');

void main() {
  group('plain descriptor', () {
    test('DRM-free multi-file descriptor with chapter titles', () {
      final files = [for (var i = 0; i < 12; i++) _file(i)];
      final r = _validate({
        'files': files,
        'chapters': [
          for (var i = 0; i < 12; i++)
            {'title': 'Chapter ${i + 1}', 'durationSeconds': 600},
        ],
      });
      final d = _accepted(r);
      expect((r as ContractAccepted).issues, isEmpty);
      expect(d.files, hasLength(12));
      expect(d.chapters, hasLength(12));
      expect(d.chapters[3].title, 'Chapter 4');
      for (var i = 0; i < 12; i++) {
        expect(d.files[i].url, Uri.parse('https://ia800.archive.org/b/$i.mp3'));
        expect(d.files[i].sizeBytes, 1000 + i);
        expect(d.files[i].mimeType, 'audio/mpeg');
        expect(d.files[i].sha256, isNull);
        expect(d.files[i].headers, isEmpty);
        expect(d.files[i].iv, isNull);
        expect(d.ivForFile(i), isNull);
      }
      expect(d.isEncrypted, isFalse);
      expect(d.contentKey, isNull);
      expect(d.expiresAt, isNull);
      expect(d.totalBytes, 12 * 1000 + 66);
    });

    test('lists are unmodifiable', () {
      final d = _accepted(_withFile(_file(0)));
      expect(() => d.files.add(d.files.first), throwsUnsupportedError);
      expect(() => d.files.first.headers['x'] = 'y', throwsUnsupportedError);
    });

    test('null contentKey counts as absent', () {
      expect(_accepted(_withKey(null)).isEncrypted, isFalse);
    });

    test('unknown fields are ignored, including path-like names (T8)', () {
      final d = _accepted(
        _validate({
          'files': [
            _file(0, {
              'name': '../../../etc/passwd',
              'path': '/data/data/app/databases/x.db',
              'fileName': 'a\u0000b',
            }),
          ],
          'decrypt': 'function (b) { return b; }',
          'transform': {'kind': 'js'},
        }),
      );
      expect(d.files.single.url.path, '/b/0.mp3');
    });

    test('the same input validates to equal values', () {
      final json = {
        'files': [
          _file(0, {
            'sha256': _rep(64, 'a'),
            'headers': {'Authorization': 'Bearer t'},
            'iv': _b64(16),
          }),
          _file(1, {'iv': _b64(16, 9)}),
        ],
        'contentKey': {
          'scheme': 'aes-256-ctr',
          'key': _b64(32),
          'perFile': true,
        },
        'expiresAt': '2026-12-10T13:00:00Z',
      };
      final a = _accepted(_validate(json));
      final b = _accepted(_validate(json));
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.files.first, b.files.first);
      expect(a.contentKey, b.contentKey);
    });
  });

  group('top level', () {
    final shapes = <String, (Object?, ContractReason, String)>{
      'null': (null, ContractReason.missingField, ''),
      'list': (<Object?>[], ContractReason.notAnObject, ''),
      'string': ('files', ContractReason.notAnObject, ''),
      'number': (1, ContractReason.notAnObject, ''),
      'non-string keys': ({1: 2}, ContractReason.notAnObject, ''),
      'no files': (<String, Object?>{}, ContractReason.missingField, 'files'),
      'files not a list': (
        {'files': _file(0)},
        ContractReason.notAList,
        'files',
      ),
      'files empty': ({'files': <Object?>[]}, ContractReason.empty, 'files'),
      'file not an object': (
        {
          'files': [_file(0), 'https://ia800.archive.org/b/1.mp3'],
        },
        ContractReason.notAnObject,
        'files[1]',
      ),
      'file null': (
        {
          'files': [null],
        },
        ContractReason.notAnObject,
        'files[0]',
      ),
    };
    shapes.forEach((name, c) {
      test('$name is rejected', () {
        _expectRejected(_validate(c.$1), c.$2, c.$3);
      });
    });

    test('${ContractLimits.maxDownloadFiles} files are accepted, one more '
        'rejects', () {
      List<Object?> files(int n) => [
        for (var i = 0; i < n; i++) _file(i, {'sizeBytes': 1}),
      ];
      expect(
        _accepted(_validate({'files': files(ContractLimits.maxDownloadFiles)}))
            .files,
        hasLength(ContractLimits.maxDownloadFiles),
      );
      _expectRejected(
        _validate({'files': files(ContractLimits.maxDownloadFiles + 1)}),
        ContractReason.tooMany,
        'files',
      );
    });

    test('one bad file among good ones rejects the whole descriptor', () {
      final files = [
        for (var i = 0; i < 12; i++)
          i == 7 ? _file(i, {'url': 'https://evil.example/7.mp3'}) : _file(i),
      ];
      _expectRejected(
        _validate({'files': files}),
        ContractReason.urlNotAllowed,
        'files[7].url',
      );
    });

    test('a bad chapter list is dropped, the files are kept', () {
      final r = _validate({
        'files': [_file(0)],
        'chapters': [
          {'title': 'One'},
          {'durationSeconds': 3},
        ],
      });
      final d = _accepted(r);
      expect(d.chapters, isEmpty);
      expect(d.files, hasLength(1));
      expect(
        (r as ContractAccepted).issues.single,
        const ContractIssue(
          kind: ContractIssueKind.fieldDropped,
          path: 'chapters',
          reason: ContractReason.missingField,
        ),
      );
    });
  });

  group('file url', () {
    final accepted = {
      'https://ia800.archive.org/b/1.mp3': 'https://ia800.archive.org/b/1.mp3',
      'HTTPS://IA800.Archive.ORG/b/1.mp3': 'https://ia800.archive.org/b/1.mp3',
      'https://ia800.archive.org:443/b/1.mp3':
          'https://ia800.archive.org/b/1.mp3',
      'https://ia800.archive.org./b/1.mp3': 'https://ia800.archive.org/b/1.mp3',
      'https://librivox.org/b/1.mp3?sig=abc&exp=1#frag':
          'https://librivox.org/b/1.mp3?sig=abc&exp=1',
      'https://cdn.store.example/x': 'https://cdn.store.example/x',
    };
    accepted.forEach((url, expected) {
      test('$url is accepted', () {
        final d = _accepted(_withFile(_file(0, {'url': url})));
        expect(d.files.single.url.toString(), expected);
      });
    });

    final refused = <String, ContractReason>{
      'https://evil.example/1.mp3': ContractReason.urlNotAllowed,
      'https://archive.org/1.mp3': ContractReason.urlNotAllowed,
      'https://a.b.archive.org/1.mp3': ContractReason.urlNotAllowed,
      'https://librivox.org.evil.example/1.mp3': ContractReason.urlNotAllowed,
      'https://evil-librivox.org/1.mp3': ContractReason.urlNotAllowed,
      'https://store.example/1.mp3': ContractReason.urlNotAllowed,
      'http://librivox.org/1.mp3': ContractReason.invalidUrl,
      'ftp://librivox.org/1.mp3': ContractReason.invalidUrl,
      'file:///etc/passwd': ContractReason.invalidUrl,
      'content://media/1': ContractReason.invalidUrl,
      'data:audio/mpeg;base64,AAAA': ContractReason.invalidUrl,
      'javascript:alert(1)': ContractReason.invalidUrl,
      '/b/1.mp3': ContractReason.invalidUrl,
      '../../b/1.mp3': ContractReason.invalidUrl,
      'https://librivox.org@evil.example/1.mp3': ContractReason.invalidUrl,
      'https://evil.example@librivox.org/1.mp3': ContractReason.invalidUrl,
      'https://user:pw@librivox.org/1.mp3': ContractReason.invalidUrl,
      'https://@librivox.org/1.mp3': ContractReason.invalidUrl,
      'https://librivox.org:8443/1.mp3': ContractReason.invalidUrl,
      'https://librivox.org:80/1.mp3': ContractReason.invalidUrl,
      'https://librivox.org\\.evil.example/1.mp3': ContractReason.invalidUrl,
      'https://librivox.org%2eevil.example/1.mp3': ContractReason.invalidUrl,
      'https://127.0.0.1/1.mp3': ContractReason.urlNotAllowed,
      'https://[::1]/1.mp3': ContractReason.urlNotAllowed,
      'https://10.0.0.5/1.mp3': ContractReason.urlNotAllowed,
      'https://librivox.org/a b.mp3': ContractReason.invalidUrl,
      'https://librivox.org/a\n.mp3': ContractReason.invalidUrl,
      'https://librivox.org/\u202E3pm.exe': ContractReason.invalidUrl,
      ' https://librivox.org/1.mp3': ContractReason.invalidUrl,
      'https://l\u00EFbrivox.org/1.mp3': ContractReason.invalidUrl,
      'https://': ContractReason.invalidUrl,
      '': ContractReason.invalidUrl,
    };
    refused.forEach((url, reason) {
      test('${_show(url)} rejects the descriptor', () {
        final r = _withFile(_file(0, {'url': url}));
        final rejection = _rejected(r);
        expect(rejection.path, 'files[0].url');
        expect(rejection.faultReason, 'invalid-descriptor');
        expect(
          rejection.reason,
          anyOf(ContractReason.urlNotAllowed, ContractReason.invalidUrl),
        );
        expect(rejection.reason, reason);
      });
    });

    test('a URL over ${ContractLimits.urlMaxLength} characters rejects', () {
      const prefix = 'https://librivox.org/';
      String url(int n) => '$prefix${_rep(n - prefix.length)}';
      _accepted(_withFile(_file(0, {'url': url(ContractLimits.urlMaxLength)})));
      _expectRejected(
        _withFile(_file(0, {'url': url(ContractLimits.urlMaxLength + 1)})),
        ContractReason.tooLong,
        'files[0].url',
      );
    });

    final wrongTypes = <Object?>[
      42,
      true,
      ['https://librivox.org/1.mp3'],
      {'href': 'https://librivox.org/1.mp3'},
    ];
    for (final v in wrongTypes) {
      test('url $v rejects', () {
        _expectRejected(
          _withFile(_file(0, {'url': v})),
          ContractReason.wrongType,
          'files[0].url',
        );
      });
    }

    test('a missing url rejects', () {
      _expectRejected(
        _withFile(_file(0)..remove('url')),
        ContractReason.missingField,
        'files[0].url',
      );
    });

    test('duplicate URLs reject, also after normalisation', () {
      _expectRejected(
        _validate({
          'files': [
            _file(0),
            _file(1, {'url': 'HTTPS://IA800.archive.org.:443/b/0.mp3#x'}),
          ],
        }),
        ContractReason.duplicateId,
        'files[1].url',
      );
    });

    test('URLs differing only in the query are distinct', () {
      final d = _accepted(
        _validate({
          'files': [
            _file(0, {'url': 'https://librivox.org/f?part=1'}),
            _file(1, {'url': 'https://librivox.org/f?part=2'}),
          ],
        }),
      );
      expect(d.files, hasLength(2));
    });
  });

  group('sizeBytes (T8)', () {
    final good = <Object, int>{
      1: 1,
      1000.0: 1000,
      _gb: _gb,
      _gb.toDouble(): _gb,
    };
    good.forEach((v, expected) {
      test('$v is accepted', () {
        expect(
          _accepted(_withFile(_file(0, {'sizeBytes': v})))
              .files
              .single
              .sizeBytes,
          expected,
        );
      });
    });

    final bad = <Object?, ContractReason>{
      0: ContractReason.outOfRange,
      -1: ContractReason.outOfRange,
      1.5: ContractReason.outOfRange,
      _gb + 1: ContractReason.outOfRange,
      9007199254740992: ContractReason.outOfRange,
      double.nan: ContractReason.outOfRange,
      double.infinity: ContractReason.outOfRange,
      '1000': ContractReason.wrongType,
      true: ContractReason.wrongType,
      null: ContractReason.missingField,
    };
    bad.forEach((v, reason) {
      test('$v rejects', () {
        _expectRejected(
          _withFile(_file(0, {'sizeBytes': v})),
          reason,
          'files[0].sizeBytes',
        );
      });
    });

    test('the total is capped at maxDownloadBytes', () {
      const half = _gb ~/ 2;
      _accepted(
        _validate({
          'files': [
            _file(0, {'sizeBytes': half}),
            _file(1, {'sizeBytes': _gb - half}),
          ],
        }),
      );
      _expectRejected(
        _validate({
          'files': [
            _file(0, {'sizeBytes': half}),
            _file(1, {'sizeBytes': _gb - half}),
            _file(2, {'sizeBytes': 1}),
          ],
        }),
        ContractReason.outOfRange,
        'files[2].sizeBytes',
      );
    });

    test('aes-256-gcm files hold at least the tag and one byte', () {
      _expectRejected(
        _withKey(_gcmKey(), [
          _file(0, {'sizeBytes': 16}),
        ]),
        ContractReason.outOfRange,
        'files[0].sizeBytes',
      );
      _accepted(
        _withKey(_gcmKey(), [
          _file(0, {'sizeBytes': 17}),
        ]),
      );
    });
  });

  group('mimeType', () {
    final good = {
      'audio/mpeg': 'audio/mpeg',
      'Audio/MP4': 'audio/mp4',
      'audio/x-m4b': 'audio/x-m4b',
      'application/octet-stream': 'application/octet-stream',
      'audio/vnd.example+ogg': 'audio/vnd.example+ogg',
    };
    good.forEach((v, expected) {
      test('$v is accepted', () {
        expect(
          _accepted(_withFile(_file(0, {'mimeType': v}))).files.single.mimeType,
          expected,
        );
      });
    });

    final bad = <Object?, ContractReason>{
      'audio': ContractReason.unknownValue,
      'audio/': ContractReason.unknownValue,
      '/mpeg': ContractReason.unknownValue,
      'audio/mpeg/x': ContractReason.unknownValue,
      'audio/mpeg; codecs=mp3': ContractReason.unknownValue,
      'audio/mp eg': ContractReason.unknownValue,
      'audio/mpeg\n': ContractReason.unknownValue,
      ' audio/mpeg': ContractReason.unknownValue,
      'audio/mp\u00E9g': ContractReason.unknownValue,
      '': ContractReason.unknownValue,
      'audio/${_rep(250)}': ContractReason.tooLong,
      42: ContractReason.wrongType,
      null: ContractReason.missingField,
    };
    bad.forEach((v, reason) {
      test('${_show(v)} rejects', () {
        _expectRejected(
          _withFile(_file(0, {'mimeType': v})),
          reason,
          'files[0].mimeType',
        );
      });
    });
  });

  group('sha256 (T8)', () {
    final digest = _hex(_bytes(32, 0xA0));
    test('lower case hex is kept', () {
      expect(
        _accepted(_withFile(_file(0, {'sha256': digest}))).files.single.sha256,
        digest,
      );
    });
    test('upper case hex is kept in lower case', () {
      expect(
        _accepted(_withFile(_file(0, {'sha256': digest.toUpperCase()})))
            .files
            .single
            .sha256,
        digest,
      );
    });

    final bad = <Object?, ContractReason>{
      digest.substring(1): ContractReason.invalidEncoding,
      '${digest}0': ContractReason.invalidEncoding,
      '${digest.substring(1)}g': ContractReason.invalidEncoding,
      '0x${digest.substring(2)}': ContractReason.invalidEncoding,
      '$digest\n': ContractReason.invalidEncoding,
      ' ${digest.substring(1)}': ContractReason.invalidEncoding,
      base64.encode(_bytes(32, 0xA0)): ContractReason.invalidEncoding,
      '': ContractReason.invalidEncoding,
      42: ContractReason.wrongType,
      <Object?>[]: ContractReason.wrongType,
    };
    bad.forEach((v, reason) {
      test('${_show(v)} rejects (a bad checksum is never dropped)', () {
        _expectRejected(
          _withFile(_file(0, {'sha256': v})),
          reason,
          'files[0].sha256',
        );
      });
    });
  });

  group('headers', () {
    test('allowed headers are kept with lower-case names', () {
      final f = _accepted(
        _withFile(
          _file(0, {
            'headers': {
              'Authorization': 'Bearer abc.def',
              'Cookie': 'session=1; other=2',
              'User-Agent': 'GolpoStore/1.0 (+https://store.example)',
              'X-Request-Token': 'v',
            },
          }),
        ),
      ).files.single;
      expect(f.headers, {
        'authorization': 'Bearer abc.def',
        'cookie': 'session=1; other=2',
        'user-agent': 'GolpoStore/1.0 (+https://store.example)',
        'x-request-token': 'v',
      });
    });

    final forbidden = [
      'Host',
      'HOST',
      'Range',
      'If-Range',
      'If-Match',
      'If-None-Match',
      'If-Modified-Since',
      'If-Unmodified-Since',
      'Accept-Encoding',
      'Connection',
      'Keep-Alive',
      'Content-Length',
      'Transfer-Encoding',
      'TE',
      'Trailer',
      'Upgrade',
      'Expect',
      'HTTP2-Settings',
      'Proxy-Authorization',
      'Proxy-Connection',
      'proxy-anything',
    ];
    for (final name in forbidden) {
      test('$name is refused', () {
        _expectRejected(
          _withFile(
            _file(0, {
              'headers': {'X-Ok': 'a', name: 'b'},
            }),
          ),
          ContractReason.forbiddenHeader,
          'files[0].headers[1]',
        );
      });
    }

    final badNames = <String, ContractReason>{
      'X Token': ContractReason.invalidEncoding,
      'X:Token': ContractReason.invalidEncoding,
      'X\nHost': ContractReason.invalidEncoding,
      'X-T\u00F6k\u00E9n': ContractReason.invalidEncoding,
      'X(1)': ContractReason.invalidEncoding,
      '': ContractReason.empty,
      _rep(ContractLimits.downloadHeaderNameMaxLength + 1, 'x'):
          ContractReason.tooLong,
    };
    badNames.forEach((name, reason) {
      test('name ${_show(name)} rejects', () {
        _expectRejected(
          _withFile(
            _file(0, {
              'headers': {name: 'v'},
            }),
          ),
          reason,
          'files[0].headers[0]',
        );
      });
    });

    final badValues = <Object?, ContractReason>{
      'a\r\nHost: evil.example': ContractReason.invalidEncoding,
      'a\n': ContractReason.invalidEncoding,
      '\tvalue': ContractReason.invalidEncoding,
      ' lead': ContractReason.invalidEncoding,
      'trail ': ContractReason.invalidEncoding,
      'caf\u00E9': ContractReason.invalidEncoding,
      'nul\u0000': ContractReason.invalidEncoding,
      'del\u007f': ContractReason.invalidEncoding,
      '': ContractReason.empty,
      _rep(ContractLimits.downloadHeaderValueMaxLength + 1):
          ContractReason.tooLong,
      42: ContractReason.wrongType,
      <Object?>['a']: ContractReason.wrongType,
      null: ContractReason.missingField,
    };
    badValues.forEach((value, reason) {
      test('value ${_show(value).length > 40 ? 'long' : _show(value)} '
          'rejects', () {
        _expectRejected(
          _withFile(
            _file(0, {
              'headers': {'X-Secret-Name': value},
            }),
          ),
          reason,
          'files[0].headers[0]',
        );
      });
    });

    test('boundary lengths are accepted', () {
      final name = _rep(ContractLimits.downloadHeaderNameMaxLength, 'x');
      final value = _rep(ContractLimits.downloadHeaderValueMaxLength);
      expect(
        _accepted(
          _withFile(
            _file(0, {
              'headers': {name: value},
            }),
          ),
        ).files.single.headers[name],
        value,
      );
    });

    test('names repeated in another case reject', () {
      _expectRejected(
        _withFile(
          _file(0, {
            'headers': {'X-A': '1', 'x-a': '2'},
          }),
        ),
        ContractReason.duplicateId,
        'files[0].headers[1]',
      );
    });

    test('${ContractLimits.maxDownloadHeaders} headers are accepted, one more '
        'rejects', () {
      Map<String, Object?> headers(int n) => {
        for (var i = 0; i < n; i++) 'X-H$i': 'v',
      };
      _accepted(
        _withFile(
          _file(0, {'headers': headers(ContractLimits.maxDownloadHeaders)}),
        ),
      );
      _expectRejected(
        _withFile(
          _file(0, {'headers': headers(ContractLimits.maxDownloadHeaders + 1)}),
        ),
        ContractReason.tooMany,
        'files[0].headers',
      );
    });

    for (final v in <Object?>[
      'Authorization: x',
      ['Authorization', 'x'],
      42,
    ]) {
      test('headers $v rejects', () {
        _expectRejected(
          _withFile(_file(0, {'headers': v})),
          ContractReason.wrongType,
          'files[0].headers',
        );
      });
    }

    test('null headers count as absent', () {
      expect(
        _accepted(_withFile(_file(0, {'headers': null}))).files.single.headers,
        isEmpty,
      );
    });

    test('paths never carry the plugin header name or value', () {
      final r = _rejected(
        _withFile(
          _file(0, {
            'headers': {'X-Leak-Name': 'leak\nvalue'},
          }),
        ),
      );
      expect(r.message, isNot(contains('Leak')));
      expect(r.message, isNot(contains('leak')));
    });
  });

  group('expiresAt', () {
    test('is kept as UTC', () {
      final d = _accepted(
        _validate({
          'files': [_file(0)],
          'expiresAt': '2026-12-10T14:30:00+02:00',
        }),
      );
      expect(d.expiresAt, DateTime.utc(2026, 12, 10, 12, 30));
      expect(d.expiresAt!.isUtc, isTrue);
    });

    test('a past expiry is accepted and needs a refresh', () {
      final d = _accepted(
        _validate({
          'files': [_file(0)],
          'expiresAt': '2026-12-10T11:00:00Z',
        }),
      );
      expect(d.needsRefresh(_now), isTrue);
    });

    test('refresh is needed within 60 seconds of expiry, not before', () {
      DownloadDescriptor at(String t) => _accepted(
        _validate({
          'files': [_file(0)],
          'expiresAt': t,
        }),
      );
      expect(at('2026-12-10T12:01:00Z').needsRefresh(_now), isTrue);
      expect(at('2026-12-10T12:01:00.001Z').needsRefresh(_now), isFalse);
      expect(at('2026-12-10T12:00:59Z').needsRefresh(_now), isTrue);
      expect(at('2026-12-10T12:01:01Z').needsRefresh(_now.toLocal()), isFalse);
      expect(_accepted(_withFile(_file(0))).needsRefresh(_now), isFalse);
    });

    final bad = <Object?, ContractReason>{
      '2026-12-10': ContractReason.invalidDate,
      '2026-12-10T12:00:00': ContractReason.invalidDate,
      '2026-02-30T12:00:00Z': ContractReason.invalidDate,
      '2026-12-10T24:00:00Z': ContractReason.invalidDate,
      'tomorrow': ContractReason.invalidDate,
      '': ContractReason.invalidDate,
      1765368000: ContractReason.wrongType,
      true: ContractReason.wrongType,
    };
    bad.forEach((v, reason) {
      test('$v rejects', () {
        _expectRejected(
          _validate({
            'files': [_file(0)],
            'expiresAt': v,
          }),
          reason,
          'expiresAt',
        );
      });
    });
  });

  group('content key', () {
    test('supported scheme accepted: aes-256-gcm, 32 byte key, 12 byte IV', () {
      final d = _accepted(_withKey(_gcmKey()));
      final key = d.contentKey!;
      expect(key.scheme, ContentKeyScheme.aes256Gcm);
      expect(key.key, _bytes(32));
      expect(key.iv, _bytes(12, 100));
      expect(key.perFile, isFalse);
      expect(d.isEncrypted, isTrue);
      expect(d.ivForFile(0), _bytes(12, 100));
    });

    final schemes = {
      'aes-128-ctr': (ContentKeyScheme.aes128Ctr, 16, 16),
      'aes-256-ctr': (ContentKeyScheme.aes256Ctr, 32, 16),
      'aes-256-gcm': (ContentKeyScheme.aes256Gcm, 32, 12),
    };
    schemes.forEach((name, s) {
      final (scheme, keyLength, ivLength) = s;
      group(name, () {
        test('wire name and lengths', () {
          expect(scheme.wireName, name);
          expect(scheme.keyLength, keyLength);
          expect(scheme.ivLength, ivLength);
          expect(scheme.isAuthenticated, name.endsWith('gcm'));
          expect(ContentKeyScheme.fromWireName(name), scheme);
        });

        test('exact lengths are accepted', () {
          final key = _accepted(
            _withKey({
              'scheme': name,
              'key': _b64(keyLength),
              'iv': _b64(ivLength, 7),
            }),
          ).contentKey!;
          expect(key.scheme, scheme);
          expect(key.key, hasLength(keyLength));
          expect(key.iv, hasLength(ivLength));
        });

        for (final n in [0, 1, keyLength - 1, keyLength + 1, 24, 47]) {
          if (n == keyLength) continue;
          test('a $n byte key rejects', () {
            _expectRejected(
              _withKey({'scheme': name, 'key': _b64(n), 'iv': _b64(ivLength)}),
              ContractReason.outOfRange,
              'contentKey.key',
            );
          });
        }

        for (final n in [0, 8, ivLength - 1, ivLength + 1, 12, 16, 32]) {
          if (n == ivLength) continue;
          test('a $n byte IV rejects', () {
            _expectRejected(
              _withKey({'scheme': name, 'key': _b64(keyLength), 'iv': _b64(n)}),
              ContractReason.outOfRange,
              'contentKey.iv',
            );
          });
        }

        test('a missing IV rejects (no default IV)', () {
          _expectRejected(
            _withKey({'scheme': name, 'key': _b64(keyLength)}),
            ContractReason.missingField,
            'contentKey.iv',
          );
        });

        test('per-file IVs of $ivLength bytes are accepted', () {
          final d = _accepted(
            _withKey(
              {'scheme': name, 'key': _b64(keyLength), 'perFile': true},
              [
                for (var i = 0; i < 3; i++)
                  _file(i, {'iv': _b64(ivLength, 10 * i)}),
              ],
            ),
          );
          expect(d.contentKey!.perFile, isTrue);
          expect(d.contentKey!.iv, isNull);
          for (var i = 0; i < 3; i++) {
            expect(d.files[i].iv, _bytes(ivLength, 10 * i));
            expect(d.ivForFile(i), _bytes(ivLength, 10 * i));
          }
        });
      });
    });

    test('an all-zero key is accepted (the spec does not forbid it)', () {
      final key = _accepted(
        _withKey(_gcmKey({'key': base64.encode(List.filled(32, 0))})),
      ).contentKey!;
      expect(key.key, everyElement(0));
    });

    group('unsupported cipher', () {
      final schemes = <Object?, ContractReason>{
        'plugin-js': ContractReason.unknownValue,
        'AES-256-GCM': ContractReason.unknownValue,
        'aes-256-gcm ': ContractReason.unknownValue,
        ' aes-256-gcm': ContractReason.unknownValue,
        'aes_256_gcm': ContractReason.unknownValue,
        'aes256gcm': ContractReason.unknownValue,
        'aes-192-ctr': ContractReason.unknownValue,
        'aes-256-cbc': ContractReason.unknownValue,
        'aes-128-gcm': ContractReason.unknownValue,
        'chacha20-poly1305': ContractReason.unknownValue,
        'none': ContractReason.unknownValue,
        'plain': ContractReason.unknownValue,
        '': ContractReason.unknownValue,
        'aes-256-gcm\u0000': ContractReason.unknownValue,
        '\u0430es-256-gcm': ContractReason.unknownValue,
        42: ContractReason.wrongType,
        true: ContractReason.wrongType,
        <Object?>['aes-256-gcm']: ContractReason.wrongType,
        {'name': 'aes-256-gcm'}: ContractReason.wrongType,
        null: ContractReason.missingField,
      };
      schemes.forEach((scheme, reason) {
        test('scheme ${_show(scheme)} rejects with unsupported-cipher', () {
          _expectRejected(
            _withKey(_gcmKey({'scheme': scheme})),
            reason,
            'contentKey.scheme',
            fault: 'unsupported-cipher',
          );
        });
      });

      test('a key without a scheme rejects with unsupported-cipher', () {
        _expectRejected(
          _withKey({'key': _b64(32), 'iv': _b64(12)}),
          ContractReason.missingField,
          'contentKey.scheme',
          fault: 'unsupported-cipher',
        );
      });

      test('a custom scheme wins over every other problem', () {
        _expectRejected(
          _validate({
            'files': 'not a list',
            'expiresAt': 7,
            'contentKey': {'scheme': 'plugin-js', 'key': 'x'},
          }),
          ContractReason.unknownValue,
          'contentKey.scheme',
          fault: 'unsupported-cipher',
        );
      });

      test('a decryption function in the key rejects', () {
        _expectRejected(
          _withKey(_gcmKey({'decrypt': (List<int> b) => b})),
          ContractReason.wrongType,
          'contentKey',
          fault: 'unsupported-cipher',
        );
      });

      test('a function as the content key rejects', () {
        _expectRejected(
          _withKey((List<int> b) => b),
          ContractReason.wrongType,
          'contentKey',
          fault: 'unsupported-cipher',
        );
      });

      test('other non-JSON values in the key reject', () {
        _expectRejected(
          _withKey(_gcmKey({'key': DateTime.utc(2026)})),
          ContractReason.wrongType,
          'contentKey',
          fault: 'unsupported-cipher',
        );
      });
    });

    test('unknown JSON fields in the key are ignored, never executed', () {
      final key = _accepted(
        _withKey(
          _gcmKey({
            'decrypt': 'function (b) { return b; }',
            'mode': 'custom',
            'tagLength': 4,
          }),
        ),
      ).contentKey!;
      expect(key.scheme, ContentKeyScheme.aes256Gcm);
    });

    final shapes = <Object?, ContractReason>{
      'plugin-js': ContractReason.notAnObject,
      42: ContractReason.notAnObject,
      <Object?>[]: ContractReason.notAnObject,
      false: ContractReason.notAnObject,
    };
    shapes.forEach((v, reason) {
      test('contentKey ${_show(v)} rejects as invalid-descriptor', () {
        _expectRejected(_withKey(v), reason, 'contentKey');
      });
    });

    test('a missing key rejects', () {
      _expectRejected(
        _withKey({'scheme': 'aes-256-gcm', 'iv': _b64(12)}),
        ContractReason.missingField,
        'contentKey.key',
      );
    });

    for (final v in <Object?>[
      42,
      _bytes(32),
      {'b64': _b64(32)},
    ]) {
      test('key ${v.runtimeType} rejects', () {
        _expectRejected(
          _withKey(_gcmKey({'key': v})),
          ContractReason.wrongType,
          'contentKey.key',
        );
      });
    }

    group('perFile', () {
      List<Object?> files(int n, {int ivLength = 16}) => [
        for (var i = 0; i < n; i++) _file(i, {'iv': _b64(ivLength, i)}),
      ];
      Map<String, Object?> ctr([Map<String, Object?> extra = const {}]) => {
        'scheme': 'aes-256-ctr',
        'key': _b64(32),
        'perFile': true,
        ...extra,
      };

      test('repeated per-file IVs are accepted (the store chose them)', () {
        final d = _accepted(
          _withKey(ctr(), [
            _file(0, {'iv': _b64(16)}),
            _file(1, {'iv': _b64(16)}),
          ]),
        );
        expect(d.ivForFile(0), d.ivForFile(1));
      });

      test('a book IV together with perFile rejects', () {
        _expectRejected(
          _withKey(ctr({'iv': _b64(16)}), files(2)),
          ContractReason.unexpectedField,
          'contentKey.iv',
        );
      });

      test('a file without its IV rejects', () {
        _expectRejected(
          _withKey(ctr(), [...files(2), _file(2)]),
          ContractReason.missingField,
          'files[2].iv',
        );
      });

      test('a file IV of the wrong length rejects', () {
        _expectRejected(
          _withKey(ctr(), [
            _file(0, {'iv': _b64(16)}),
            _file(1, {'iv': _b64(12)}),
          ]),
          ContractReason.outOfRange,
          'files[1].iv',
        );
      });

      test('a badly encoded file IV rejects', () {
        _expectRejected(
          _withKey(ctr(), [
            _file(0, {'iv': _b64(16).replaceAll('=', '')}),
          ]),
          ContractReason.invalidEncoding,
          'files[0].iv',
        );
      });

      test('a file IV without perFile rejects', () {
        _expectRejected(
          _withKey(_gcmKey(), [
            _file(0, {'iv': _b64(12)}),
          ]),
          ContractReason.unexpectedField,
          'files[0].iv',
        );
      });

      test('a file IV in a plain descriptor rejects', () {
        _expectRejected(
          _withFile(_file(0, {'iv': _b64(16)})),
          ContractReason.unexpectedField,
          'files[0].iv',
        );
      });

      test('perFile false behaves like absent', () {
        final key = _accepted(_withKey(_gcmKey({'perFile': false})))
            .contentKey!;
        expect(key.perFile, isFalse);
        expect(key.iv, hasLength(12));
      });

      for (final v in <Object?>['true', 1, 0, <Object?>[]]) {
        test('perFile ${_show(v)} rejects', () {
          _expectRejected(
            _withKey(ctr({'perFile': v}), files(1)),
            ContractReason.wrongType,
            'contentKey.perFile',
          );
        });
      }
    });

    group('encoding', () {
      final key32 = _b64(32);
      final key16 = _b64(16);
      // Flips the lowest unused bit of the last data character.
      String nonCanonical(String b64) {
        final pad = b64.indexOf('=');
        final i = pad - 1;
        const alphabet =
            'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
        final c = alphabet[alphabet.indexOf(b64[i]) ^ 1];
        return '${b64.substring(0, i)}$c${b64.substring(i + 1)}';
      }

      test('the test keys need padding', () {
        expect(key32, endsWith('='));
        expect(key16, endsWith('=='));
        expect(nonCanonical(key32), isNot(key32));
        expect(nonCanonical(key32), hasLength(key32.length));
      });

      final bad = <String, (Map<String, Object?>, ContractReason)>{
        'url-safe alphabet': (
          {'key': base64Url.encode(List.filled(32, 0xFB))},
          ContractReason.invalidEncoding,
        ),
        'missing padding': (
          {'key': key32.replaceAll('=', '')},
          ContractReason.invalidEncoding,
        ),
        'extra padding': ({'key': '$key32='}, ContractReason.invalidEncoding),
        'padding as %3D': (
          {'key': key32.replaceAll('=', '%3D')},
          ContractReason.invalidEncoding,
        ),
        'padding in the middle': (
          {'key': 'AAA=${key32.substring(4)}'},
          ContractReason.invalidEncoding,
        ),
        'embedded newline': (
          {'key': '${key32.substring(0, 20)}\n${key32.substring(20)}'},
          ContractReason.invalidEncoding,
        ),
        'trailing newline': (
          {'key': '$key32\n'},
          ContractReason.invalidEncoding,
        ),
        'leading space': ({'key': ' $key32'}, ContractReason.invalidEncoding),
        'trailing space': ({'key': '$key32 '}, ContractReason.invalidEncoding),
        'non-canonical trailing bits (one pad)': (
          {'key': nonCanonical(key32)},
          ContractReason.invalidEncoding,
        ),
        'hex of the right byte count': (
          {'key': _hex(_bytes(32))},
          ContractReason.outOfRange,
        ),
        'hex of a 16 byte key': (
          {'key': _hex(_bytes(16))},
          ContractReason.outOfRange,
        ),
        'non-ASCII digits': (
          {'key': '${key32.substring(0, 42)}\u0661='},
          ContractReason.invalidEncoding,
        ),
        'full-width letters': (
          {'key': '\uFF21${key32.substring(1)}'},
          ContractReason.invalidEncoding,
        ),
        'data URL': (
          {'key': 'data:;base64,$key32'},
          ContractReason.invalidEncoding,
        ),
        'empty': ({'key': ''}, ContractReason.outOfRange),
        'very long': ({'key': _rep(100000, 'A')}, ContractReason.tooLong),
        '48 bytes, 65 characters with a newline': (
          {'key': '${_b64(48)}\n'},
          ContractReason.tooLong,
        ),
        '48 bytes': ({'key': _b64(48)}, ContractReason.outOfRange),
        '49 bytes': ({'key': _b64(49)}, ContractReason.tooLong),
        'IV with padding added': (
          {'iv': '${_b64(12)}='},
          ContractReason.invalidEncoding,
        ),
        'IV url-safe': (
          {'iv': base64Url.encode(List.filled(12, 0xFF))},
          ContractReason.invalidEncoding,
        ),
      };
      bad.forEach((name, c) {
        test('$name rejects', () {
          final field = c.$1.containsKey('iv') ? 'iv' : 'key';
          _expectRejected(_withKey(_gcmKey(c.$1)), c.$2, 'contentKey.$field');
        });
      });

      test('non-canonical trailing bits with two pad characters reject', () {
        _expectRejected(
          _withKey({
            'scheme': 'aes-128-ctr',
            'key': nonCanonical(key16),
            'iv': key16,
          }),
          ContractReason.invalidEncoding,
          'contentKey.key',
        );
      });

      test('a url-safe key without - or _ is the same text and accepted', () {
        // Only bytes whose encoding avoids + and / are spelled the same in
        // both alphabets; such text is valid standard base64.
        final key = _accepted(_withKey(_gcmKey())).contentKey!;
        expect(base64.encode(key.key), base64Url.encode(key.key));
      });

      test('decodeContentKeyBytes returns unmodifiable bytes', () {
        final out = decodeContentKeyBytes(key16, 16);
        expect(out.reason, isNull);
        expect(out.bytes, _bytes(16));
        expect(() => out.bytes![0] = 0, throwsUnsupportedError);
      });
    });
  });

  group('ContentKey value', () {
    test('bytes are unmodifiable copies', () {
      final source = _bytes(32);
      final iv = _bytes(12);
      final key = ContentKey(
        scheme: ContentKeyScheme.aes256Gcm,
        key: source,
        iv: iv,
      );
      source[0] = 99;
      iv[0] = 99;
      expect(key.key[0], 1);
      expect(key.iv![0], 1);
      expect(() => key.key[0] = 0, throwsUnsupportedError);
      expect(() => key.iv![0] = 0, throwsUnsupportedError);
    });

    test('accepted key bytes are unmodifiable', () {
      final d = _accepted(_withKey(_gcmKey()));
      expect(() => d.contentKey!.key[0] = 0, throwsUnsupportedError);
      expect(() => d.contentKey!.iv![0] = 0, throwsUnsupportedError);
    });

    test('equality compares bytes; hashCode ignores them', () {
      ContentKey k(int start) => ContentKey(
        scheme: ContentKeyScheme.aes256Ctr,
        key: _bytes(32, start),
        iv: _bytes(16),
      );
      expect(k(1), k(1));
      expect(k(1), isNot(k(2)));
      expect(k(1).hashCode, k(2).hashCode);
    });

    final invalid = <String, ContentKey Function()>{
      'short key': () => ContentKey(
        scheme: ContentKeyScheme.aes256Gcm,
        key: _bytes(31),
        iv: _bytes(12),
      ),
      'long IV': () => ContentKey(
        scheme: ContentKeyScheme.aes256Gcm,
        key: _bytes(32),
        iv: _bytes(16),
      ),
      'no IV': () =>
          ContentKey(scheme: ContentKeyScheme.aes128Ctr, key: _bytes(16)),
      'per-file with IV': () => ContentKey(
        scheme: ContentKeyScheme.aes128Ctr,
        key: _bytes(16),
        iv: _bytes(16),
        perFile: true,
      ),
      'value above 255': () => ContentKey(
        scheme: ContentKeyScheme.aes128Ctr,
        key: [...List.filled(15, 0x5A), 0x15A],
        iv: _bytes(16),
      ),
      'negative value': () => ContentKey(
        scheme: ContentKeyScheme.aes128Ctr,
        key: _bytes(16),
        iv: [...List.filled(15, 0), -1],
      ),
    };
    invalid.forEach((name, make) {
      test('$name throws without naming the bytes', () {
        try {
          make();
          fail('no error');
        } on ArgumentError catch (e) {
          final text = '$e ${e.message} ${e.invalidValue}';
          expect(text, isNot(contains('5a')));
          expect(text, isNot(contains('90')));
          expect(text, isNot(contains('346')));
          expect(e.invalidValue, isNull);
        }
      });
    });
  });

  group('redaction', () {
    final keyBytes = _bytes(32, 0xC0);
    final ivBytes = _bytes(12, 0x40);
    final secrets = [
      base64.encode(keyBytes),
      base64Url.encode(keyBytes),
      _hex(keyBytes),
      _hex(keyBytes).toUpperCase(),
      keyBytes.join(', '),
      base64.encode(ivBytes),
      _hex(ivBytes),
      ivBytes.join(', '),
      'sig=SECRETSIG',
      'Bearer SECRETTOKEN',
      'SECRETTOKEN',
    ];
    void expectClean(String text) {
      for (final s in secrets) {
        expect(text, isNot(contains(s)), reason: text);
      }
    }

    test('toString of every value hides key, IV, URL query and headers', () {
      final d = _accepted(
        _validate({
          'files': [
            _file(0, {
              'url': 'https://cdn.store.example/b/1.mp3?sig=SECRETSIG',
              'headers': {'Authorization': 'Bearer SECRETTOKEN'},
              'iv': base64.encode(ivBytes),
            }),
          ],
          'contentKey': {
            'scheme': 'aes-256-gcm',
            'key': base64.encode(keyBytes),
            'perFile': true,
          },
        }),
      );
      expectClean('$d');
      expectClean('${d.files.single}');
      expectClean('${d.contentKey}');
      expect('${d.contentKey}', contains('[redacted]'));
      expect('${d.contentKey}', contains('aes-256-gcm'));
      final shared = ContentKey(
        scheme: ContentKeyScheme.aes256Gcm,
        key: keyBytes,
        iv: ivBytes,
      );
      expectClean('$shared');
      expect(
        '$shared',
        'ContentKey(aes-256-gcm, key: [redacted], '
            'iv: [redacted])',
      );
    });

    test('no rejection names the key or IV it refused', () {
      final key = base64.encode(keyBytes);
      final iv = base64.encode(ivBytes);
      final cases = <Object?>[
        {'scheme': 'aes-128-ctr', 'key': key, 'iv': iv},
        {'scheme': 'aes-256-gcm', 'key': '$key\n', 'iv': iv},
        {'scheme': 'aes-256-gcm', 'key': key.replaceAll('=', ''), 'iv': iv},
        {'scheme': 'aes-256-gcm', 'key': key, 'iv': '$iv='},
        {'scheme': 'aes-256-ctr', 'key': key, 'iv': iv},
        {'scheme': 'plugin-js', 'key': key, 'iv': iv},
        {'scheme': key, 'key': key, 'iv': iv},
        {'scheme': 'aes-256-gcm', 'key': _hex(keyBytes), 'iv': iv},
        {'scheme': 'aes-256-ctr', 'key': key, 'iv': iv, 'perFile': true},
      ];
      for (final c in cases) {
        final r = _rejected(_withKey(c));
        expectClean(r.message);
        expectClean('$r');
        expectClean(r.path);
      }
    });
  });

  group('random input', () {
    test('never throws, and accepted values keep every invariant', () {
      final random = Random(403);
      final gen = _Generator(random);
      var accepted = 0;
      var rejected = 0;
      for (var i = 0; i < 4000; i++) {
        final json = i.isEven ? gen.value(0) : gen.mutatedDescriptor();
        late final ContractResult<DownloadDescriptor> r;
        expect(() => r = _validate(json), returnsNormally, reason: '$json');
        switch (r) {
          case ContractAccepted(:final value):
            accepted++;
            _checkInvariants(value);
          case ContractRejected(:final rejection):
            rejected++;
            expect(
              rejection.faultReason,
              anyOf('invalid-descriptor', 'unsupported-cipher'),
            );
            expect(rejection.path, matches(_safePath));
            for (final s in gen.secrets) {
              expect(rejection.message, isNot(contains(s)));
            }
        }
      }
      expect(accepted, greaterThan(100));
      expect(rejected, greaterThan(100));
    });
  });
}

final _safePath = RegExp(
  r'^(|files|chapters|expiresAt|contentKey(\.(scheme|key|iv|perFile))?|'
  r'files\[\d+\](\.(url|sizeBytes|mimeType|sha256|iv|headers(\[\d+\])?))?)$',
);

void _checkInvariants(DownloadDescriptor d) {
  expect(d.files, isNotEmpty);
  expect(d.files.length, lessThanOrEqualTo(ContractLimits.maxDownloadFiles));
  final key = d.contentKey;
  final minSize = 1 + (key?.scheme.tagLength ?? 0);
  final urls = <String>{};
  var total = 0;
  for (var i = 0; i < d.files.length; i++) {
    final f = d.files[i];
    expect(f.url.scheme, 'https');
    expect(_allowlist.allowsUri(f.url), isTrue);
    expect(f.url.hasFragment, isFalse);
    expect(urls.add(f.url.toString()), isTrue);
    expect(
      f.sizeBytes,
      inInclusiveRange(minSize, ContractLimits.maxDownloadBytes),
    );
    total += f.sizeBytes;
    expect(
      f.mimeType,
      matches(RegExp(r'^[a-z0-9!#$&^_.+-]+/[a-z0-9!#$&^_.+-]+$')),
    );
    if (f.sha256 != null) expect(f.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(
      f.headers.length,
      lessThanOrEqualTo(ContractLimits.maxDownloadHeaders),
    );
    for (final MapEntry(:key, :value) in f.headers.entries) {
      expect(key, key.toLowerCase());
      expect(forbiddenDownloadHeaders.contains(key), isFalse);
      expect(key.startsWith('proxy-'), isFalse);
      expect(
        value,
        matches(RegExp(r'^[\x21-\x7E]([\x20-\x7E]*[\x21-\x7E])?$')),
      );
    }
    if (key != null && key.perFile) {
      expect(f.iv, hasLength(key.scheme.ivLength));
    } else {
      expect(f.iv, isNull);
    }
    expect(d.ivForFile(i)?.length, key?.scheme.ivLength);
  }
  expect(total, lessThanOrEqualTo(ContractLimits.maxDownloadBytes));
  if (key != null) {
    expect(key.key, hasLength(key.scheme.keyLength));
    expect(key.iv == null, key.perFile);
  }
}

/// Hostile JSON built from the descriptor vocabulary.
final class _Generator {
  _Generator(this.r);

  final Random r;

  final secrets = [_b64(32, 0xE0), _b64(16, 0xE0), _b64(12, 0xE0)];

  static const _keys = [
    'files',
    'chapters',
    'contentKey',
    'expiresAt',
    'url',
    'sizeBytes',
    'mimeType',
    'sha256',
    'headers',
    'iv',
    'scheme',
    'key',
    'perFile',
    'title',
    'Authorization',
    'Host',
    'Range',
    'x-a',
    'X-A',
    '__proto__',
    '',
  ];

  late final _strings = <String>[
    'https://ia800.archive.org/b/1.mp3',
    'https://ia800.archive.org/b/2.mp3',
    'https://librivox.org/x',
    'https://evil.example/x',
    'http://librivox.org/x',
    'https://librivox.org@evil.example/',
    'https://127.0.0.1/x',
    'aes-128-ctr',
    'aes-256-ctr',
    'aes-256-gcm',
    'plugin-js',
    'audio/mpeg',
    'Audio/MP4',
    'audio/mpeg; x=1',
    _hex(_bytes(32)),
    _rep(64, 'F'),
    '2026-12-10T13:00:00Z',
    '2026-13-10T13:00:00Z',
    'Bearer x',
    'a\r\nb',
    '',
    ' ',
    '\u202E',
    ...secrets,
    '${secrets[0]}\n',
    secrets[0].replaceAll('=', ''),
  ];

  static const _numbers = <Object>[
    0,
    1,
    -1,
    16,
    17,
    1000,
    1.5,
    double.nan,
    double.infinity,
    9007199254740991,
    9007199254740992,
    ContractLimits.maxDownloadBytes,
    ContractLimits.maxDownloadBytes + 1,
  ];

  Object? value(int depth) {
    final pick = r.nextInt(depth > 3 ? 4 : 7);
    return switch (pick) {
      0 => null,
      1 => r.nextBool(),
      2 => _numbers[r.nextInt(_numbers.length)],
      3 => _strings[r.nextInt(_strings.length)],
      4 => [for (var i = 0; i < r.nextInt(4); i++) value(depth + 1)],
      5 => _validFile(r.nextInt(3)),
      _ => {
        for (var i = 0; i < r.nextInt(6); i++)
          _keys[r.nextInt(_keys.length)]: value(depth + 1),
      },
    };
  }

  Map<String, Object?> _validFile(int i) => _file(i, {
    if (r.nextBool()) 'sha256': _hex(_bytes(32, i)),
    if (r.nextBool()) 'headers': {'Authorization': 'Bearer t$i'},
    if (r.nextInt(3) == 0) 'iv': r.nextBool() ? secrets[1] : secrets[2],
  });

  Map<String, Object?> _validKey() {
    const schemes = ['aes-128-ctr', 'aes-256-ctr', 'aes-256-gcm'];
    final scheme = schemes[r.nextInt(3)];
    return {
      'scheme': scheme,
      'key': scheme == 'aes-128-ctr' ? secrets[1] : secrets[0],
      if (r.nextBool()) 'iv': scheme.endsWith('gcm') ? secrets[2] : secrets[1],
      if (r.nextBool()) 'perFile': r.nextBool(),
    };
  }

  /// A mostly valid descriptor with one or two random substitutions.
  Object? mutatedDescriptor() {
    final files = <Object?>[
      for (var i = 0; i < 1 + r.nextInt(4); i++) _validFile(i),
    ];
    final d = <String, Object?>{
      'files': files,
      if (r.nextBool()) 'contentKey': _validKey(),
      if (r.nextBool()) 'expiresAt': '2026-12-10T13:00:00Z',
      if (r.nextInt(4) == 0)
        'chapters': [
          {'title': 'One'},
        ],
    };
    for (var m = 0; m < r.nextInt(3); m++) {
      final target = r.nextInt(3);
      if (target == 0) {
        d[_keys[r.nextInt(_keys.length)]] = value(1);
      } else if (target == 1 && files.isNotEmpty) {
        final f = files[r.nextInt(files.length)];
        if (f is Map<String, Object?>) {
          f[_keys[r.nextInt(_keys.length)]] = value(2);
        }
      } else if (d['contentKey'] case final Map<String, Object?> k) {
        k[_keys[r.nextInt(_keys.length)]] = value(2);
      }
    }
    return d;
  }
}
