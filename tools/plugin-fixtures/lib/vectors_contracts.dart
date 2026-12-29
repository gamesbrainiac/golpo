/// Source of truth of `vectors/contracts.json` (task REF-114 of
/// add-reference-plugins): what the app's result validators
/// (`packages/golpo_core/lib/src/plugins/contracts/`) do with a value a plugin
/// returned from each entry point: keep it (with the normalised value and the
/// issues for what was dropped or cut) or reject it (reason, path, and the
/// `plugin-fault` reason). The plugin SDK's validators
/// (`packages/plugin_sdk/src/contracts/`) must give the same verdicts.
///
/// Unlike the other vector files, the inputs are written by hand but the
/// expected verdicts are computed by running the REAL validators here: the
/// contracts are code, not a table, and a hand-typed expectation could only
/// repeat the validator's logic. The staleness test (`vectors_test.dart` of
/// `golpo_plugin_host`) regenerates the file with the current validators and
/// fails when the committed one differs, so a changed rule shows up as a diff
/// of this file that the SDK's `test/contracts.test.ts` must then follow.
library;

import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';

/// Contract limits the cases assume, by the names of `policy/limits.json`
/// (`contracts` group); a test checks they equal the Dart constants.
const contractLimits = <String, int>{
  'maxSearchItems': ContractLimits.maxSearchItems,
  'maxMetadataCandidates': ContractLimits.maxMetadataCandidates,
  'maxProgressEntries': ContractLimits.maxProgressEntries,
  'maxChapters': ContractLimits.maxChapters,
  'maxPeople': ContractLimits.maxPeople,
  'maxAcquireMethods': ContractLimits.maxAcquireMethods,
  'maxItemTags': ContractLimits.maxItemTags,
  'itemTagMaxLength': ContractLimits.itemTagMaxLength,
  'idMaxLength': ContractLimits.idMaxLength,
  'pageTokenMaxLength': ContractLimits.pageTokenMaxLength,
  'titleMaxLength': ContractLimits.titleMaxLength,
  'personNameMaxLength': ContractLimits.personNameMaxLength,
  'descriptionMaxLength': ContractLimits.descriptionMaxLength,
  'urlMaxLength': ContractLimits.urlMaxLength,
  'maxDurationSeconds': ContractLimits.maxDurationSeconds,
  'maxCredits': ContractLimits.maxCredits,
  'maxDownloadFiles': ContractLimits.maxDownloadFiles,
  'maxDownloadHeaders': ContractLimits.maxDownloadHeaders,
  'maxTextSearchItems': ContractLimits.maxTextSearchItems,
  'maxTextFormatEntries': ContractLimits.maxTextFormatEntries,
  'maxTextDownloadBytes': ContractLimits.maxTextDownloadBytes,
  'maxReportedIssues': ContractLimits.maxReportedIssues,
};

/// The allowlist of every case that does not name its own.
const _defaultAllowlist = ['librivox.org', '*.archive.org', 'api.example.org'];

/// The host clock of every case: progress timestamps are checked against it.
final _now = DateTime.utc(2026, 12, 10, 12);

/// A string of [times] copies of [text]; written to the file as
/// `{"\$repeat": [text, times]}` so that long values stay readable.
Map<String, Object?> _rep(String text, int times) => {
  r'$repeat': [text, times],
};

Object? _expand(Object? v) {
  if (v is Map && v.length == 1 && v.containsKey(r'$repeat')) {
    final [text, times] = v[r'$repeat']! as List<Object?>;
    return (text! as String) * (times! as int);
  }
  if (v is Map) return {for (final e in v.entries) e.key: _expand(e.value)};
  if (v is List) return [for (final e in v) _expand(e)];
  return v;
}

Map<String, Object?> _issue(ContractIssue i) => {
  'kind': i.kind.code,
  'path': i.path,
  'reason': i.reason.code,
  'index': ?i.index,
};

String _iso(DateTime t) => t.toUtc().toIso8601String();

Object _availability(PluginAvailability a) => switch (a) {
  OwnedAvailability() => 'owned',
  FreeAvailability() => 'free',
  CreditAvailability(:final credits) => {'credits': credits},
};

Map<String, Object?> _item(PluginBookItem i) => {
  'id': i.id,
  'title': i.title,
  'authors': i.authors,
  'narrators': i.narrators,
  'durationSeconds': ?i.durationSeconds,
  'coverUrl': ?i.coverUrl?.toString(),
  'availability': _availability(i.availability),
  if (i.tags.isNotEmpty) 'tags': i.tags,
};

Map<String, Object?> _details(PluginBookDetails d) => {
  ..._item(d.item),
  'description': ?d.description,
  'publisher': ?d.publisher,
  'releaseDate': ?d.releaseDate?.toString(),
  'language': ?d.language,
  if (d.series != null)
    'series': {'name': d.series!.name, 'position': ?d.series!.position},
  'chapters': [
    for (final c in d.chapters)
      {'title': c.title, 'durationSeconds': ?c.durationSeconds},
  ],
  'sampleUrl': ?d.sampleUrl?.toString(),
  'sizeBytes': ?d.sizeBytes,
  'acquireMethods': [for (final m in d.acquireMethods) m.wireName],
};

String _b64(List<int> bytes) => base64.encode(bytes);

Map<String, Object?> _download(DownloadDescriptor d) => {
  'files': [
    for (final f in d.files)
      {
        'url': f.url.toString(),
        'sizeBytes': f.sizeBytes,
        'mimeType': f.mimeType,
        'sha256': ?f.sha256,
        'headers': f.headers,
        'iv': ?(f.iv == null ? null : _b64(f.iv!)),
      },
  ],
  'chapters': [
    for (final c in d.chapters)
      {'title': c.title, 'durationSeconds': ?c.durationSeconds},
  ],
  if (d.contentKey != null)
    'contentKey': {
      'scheme': d.contentKey!.scheme.wireName,
      'key': _b64(d.contentKey!.key),
      'iv': ?(d.contentKey!.iv == null ? null : _b64(d.contentKey!.iv!)),
      'perFile': d.contentKey!.perFile,
    },
  'expiresAt': ?(d.expiresAt == null ? null : _iso(d.expiresAt!)),
};

Map<String, Object?> _textItem(TextItem t) => {
  'id': t.id,
  'title': t.title,
  'authors': t.authors,
  'language': ?t.language,
  'formats': [
    for (final f in t.formats)
      {
        'format': f.format.wireName,
        'sizeBytes': ?f.sizeBytes,
        'label': ?f.label,
      },
  ],
};

Map<String, Object?> _textDownload(TextDownloadDescriptor d) => {
  'file': {
    'url': d.file.url.toString(),
    'sizeBytes': ?d.file.sizeBytes,
    'sha256': ?d.file.sha256,
    'headers': d.file.headers,
  },
  'format': d.format.wireName,
  'expiresAt': ?(d.expiresAt == null ? null : _iso(d.expiresAt!)),
};

/// The verdict of [result] as the file records it.
Map<String, Object?> _verdict<T>(
  ContractResult<T> result,
  Object? Function(T value) encode,
) => switch (result) {
  ContractAccepted<T>(:final value, :final issues, :final omittedIssues) => {
    'ok': true,
    'value': encode(value),
    'issues': [for (final i in issues) _issue(i)],
    'omitted': omittedIssues,
  },
  ContractRejected<T>(:final rejection) => {
    'ok': false,
    'reason': rejection.reason.code,
    'path': rejection.path,
    'faultReason': rejection.faultReason,
  },
};

/// One entry-point contract the file covers.
typedef _Run = Map<String, Object?> Function(
  Object? input,
  ContractContext context,
  Map<String, Object?> options,
);

final _runs = <String, _Run>{
  'search': (i, c, o) => _verdict(
    validateSearchResult(i, c),
    (PluginSearchPage p) => {
      'items': [for (final x in p.items) _item(x)],
      'nextPage': ?p.nextPage,
    },
  ),
  'details': (i, c, o) => _verdict(
    validateDetails(i, c, expectedId: o['expectedId'] as String?),
    _details,
  ),
  'metadata': (i, c, o) => _verdict(
    validateMetadataResult(i, c),
    (List<PluginMetadataCandidate> l) => [
      for (final m in l) {..._details(m.details), 'confidence': m.confidence},
    ],
  ),
  'download': (i, c, o) =>
      _verdict(validateDownloadDescriptor(i, c), _download),
  'account': (i, c, o) => _verdict(
    validateAccountSummary(i),
    (PluginAccountSummary s) => {
      'signedIn': s.signedIn,
      'displayName': ?s.displayName,
      'creditBalance': ?s.creditBalance,
      'ownedCount': ?s.ownedCount,
    },
  ),
  'acquire': (i, c, o) => _verdict(
    validateAcquireResult(i),
    (PluginAcquireResult r) => {'status': r.status.wireName},
  ),
  'progress-pull': (i, c, o) => _verdict(
    validateProgressPull(i, c),
    (List<PluginProgressEntry> l) => [
      for (final e in l)
        {
          'bookId': e.bookId,
          'positionSeconds': e.positionSeconds,
          'finished': e.finished,
          'updatedAt': _iso(e.updatedAt),
        },
    ],
  ),
  'progress-push': (i, c, o) => _verdict(
    validatePushResult(i, pushedCount: o['pushedCount']! as int),
    (PluginPushResult r) => {'accepted': r.accepted},
  ),
  'texts': (i, c, o) => _verdict(
    validateTextSearchResult(i, c),
    (TextSearchPage p) => {
      'items': [for (final x in p.items) _textItem(x)],
      'nextPage': ?p.nextPage,
    },
  ),
  'text-download': (i, c, o) => _verdict(
    validateTextDownloadDescriptor(
      i,
      c,
      requested: o['requested'] == null
          ? null
          : TextFormat.fromWireName(o['requested']! as String),
    ),
    _textDownload,
  ),
};

/// `signIn` may resolve to nothing or to an account summary; the gateway's
/// own rule (`PluginGateway.signIn`), reproduced here because it is not a
/// validator of its own.
Map<String, Object?> _signIn(Object? input, ContractContext context) {
  if (input == null) {
    return {'ok': true, 'value': null, 'issues': <Object?>[], 'omitted': 0};
  }
  return _runs['account']!(input, context, const {});
}

// ---- inputs -----------------------------------------------------------------

/// A valid search item with [extra] fields on top.
Map<String, Object?> _book([Map<String, Object?> extra = const {}]) => {
  'id': 'B001',
  'title': 'Dracula',
  'authors': ['Bram Stoker'],
  'availability': 'free',
  ...extra,
};

Map<String, Object?> _file([Map<String, Object?> extra = const {}]) => {
  'url': 'https://api.example.org/audio/1.mp3',
  'sizeBytes': 1000,
  'mimeType': 'audio/mpeg',
  ...extra,
};

Map<String, Object?> _descriptor([Map<String, Object?> extra = const {}]) => {
  'files': [_file()],
  ...extra,
};

final _key16 = _b64(List<int>.generate(16, (i) => 0x40 + i));
final _iv16 = _b64(List<int>.generate(16, (i) => 0x80 + i));
final _key32 = _b64(List<int>.generate(32, (i) => 0x20 + i));
final _iv12 = _b64(List<int>.generate(12, (i) => 0x10 + i));

Map<String, Object?> _text([Map<String, Object?> extra = const {}]) => {
  'id': 'pg345',
  'title': 'Dracula',
  'authors': ['Bram Stoker'],
  'formats': [
    {'format': 'epub', 'sizeBytes': 600000, 'label': 'EPUB'},
  ],
  ...extra,
};

Map<String, Object?> _entry([Map<String, Object?> extra = const {}]) => {
  'bookId': 'B001',
  'positionSeconds': 120.5,
  'finished': false,
  'updatedAt': '2026-12-09T08:00:00Z',
  ...extra,
};

final class _Case {
  _Case(this.name, this.description, this.contract, this.input, this.options);
  final String name;
  final String description;
  final String contract;
  final Object? input;
  final Map<String, Object?> options;
}

List<_Case> _cases() {
  final out = <_Case>[];
  void add(
    String contract,
    String name,
    String description,
    Object? input, [
    Map<String, Object?> options = const {},
  ]) =>
      out.add(_Case('$contract/$name', description, contract, input, options));

  List<Map<String, Object?>> books(int n) => [
    for (var i = 0; i < n; i++) _book({'id': 'B$i', 'title': 'T$i'}),
  ];

  // ---- search ----
  add(
    'search',
    'valid-page',
    'a page with a next-page token keeps every item',
    {'items': books(3), 'nextPage': 'p2'},
  );
  add('search', 'all-fields', 'every optional item field is read and typed', {
    'items': [
      _book({
        'narrators': ['Alan Smith'],
        'durationSeconds': 3600.0,
        'coverUrl': 'https://Covers.Example.org/a.jpg#frag',
        'availability': {'credits': 2},
      }),
    ],
  });
  add('search', 'empty-items', 'an empty item list is a valid empty page', {
    'items': <Object?>[],
  });
  add(
    'search',
    'not-an-object',
    'a list instead of an object is rejected',
    <Object?>[],
  );
  add('search', 'null-result', 'null is rejected as not-an-object', null);
  add('search', 'string-result', 'a string result is rejected', 'oops');
  add('search', 'missing-items', 'a page without items is rejected', {});
  add('search', 'items-not-list', 'items that is not a list is rejected', {
    'items': 'x',
  });
  add('search', 'items-null', 'items: null counts as absent', {'items': null});
  add('search', 'item-not-object', 'an item that is not an object is dropped', {
    'items': [1, _book()],
  });
  add('search', 'missing-title', 'an item without a title is dropped', {
    'items': [
      {'id': 'x', 'authors': <Object?>[], 'availability': 'owned'},
      _book(),
    ],
  });
  add('search', 'missing-id', 'an item without an id is dropped', {
    'items': [
      {'title': 'T', 'authors': <Object?>[], 'availability': 'free'},
    ],
  });
  add('search', 'numeric-id', 'a numeric id is wrong-type', {
    'items': [
      _book({'id': 7}),
    ],
  });
  add('search', 'empty-id', 'an empty id is invalid', {
    'items': [
      _book({'id': ''}),
    ],
  });
  add(
    'search',
    'id-with-newline',
    'an id that sanitising would change is invalid',
    {
      'items': [
        _book({'id': 'a\nb'}),
      ],
    },
  );
  add('search', 'id-padded', 'an id with surrounding space is invalid', {
    'items': [
      _book({'id': ' a '}),
    ],
  });
  add('search', 'id-too-long', 'an id of 257 characters is invalid', {
    'items': [
      _book({'id': _rep('a', 257)}),
    ],
  });
  add('search', 'id-max-length', 'an id of 256 characters is valid', {
    'items': [
      _book({'id': _rep('a', 256)}),
    ],
  });
  add(
    'search',
    'duplicate-id',
    'the later of two items with one id is dropped',
    {
      'items': [
        _book(),
        _book({'title': 'Again'}),
      ],
    },
  );
  add('search', 'authors-missing', 'authors is required', {
    'items': [
      {'id': 'a', 'title': 'T', 'availability': 'free'},
    ],
  });
  add('search', 'authors-not-list', 'authors must be a list', {
    'items': [
      _book({'authors': 'Bram'}),
    ],
  });
  add('search', 'authors-empty-list', 'an empty authors list is allowed', {
    'items': [
      _book({'authors': <Object?>[]}),
    ],
  });
  add(
    'search',
    'bad-author-entries',
    'bad author entries are dropped one by one',
    {
      'items': [
        _book({
          'authors': ['Good', 3, '', '   ', _rep('a', 201), 'Also Good'],
        }),
      ],
    },
  );
  add('search', 'too-many-authors', 'authors beyond 20 are cut and reported', {
    'items': [
      _book({
        'authors': [for (var i = 0; i < 25; i++) 'Author $i'],
      }),
    ],
  });
  add(
    'search',
    'title-sanitised',
    'control and bidi characters are removed, tabs become spaces',
    {
      'items': [
        _book({'title': 'A\u0000B\u202eC\tD\u200bE\u00adF'}),
      ],
    },
  );
  add('search', 'title-trimmed', 'a title is trimmed', {
    'items': [
      _book({'title': '  Dracula  '}),
    ],
  });
  add(
    'search',
    'title-line-breaks',
    'line breaks in a single-line title become spaces',
    {
      'items': [
        _book({'title': 'A\r\nB\nC\rD'}),
      ],
    },
  );
  add(
    'search',
    'title-blank',
    'a title that is empty after cleaning drops the item',
    {
      'items': [
        _book({'title': '\u200b \t'}),
      ],
    },
  );
  add('search', 'title-too-long', 'a title of 301 code points drops the item', {
    'items': [
      _book({'title': _rep('a', 301)}),
    ],
  });
  add('search', 'title-max-length', 'a title of 300 code points is kept', {
    'items': [
      _book({'title': _rep('a', 300)}),
    ],
  });
  add(
    'search',
    'title-astral-count',
    'length counts code points, not UTF-16 units',
    {
      'items': [
        _book({'title': _rep('\u{1F600}', 300)}),
      ],
    },
  );
  add('search', 'title-wrong-type', 'a numeric title is wrong-type', {
    'items': [
      _book({'title': 5}),
    ],
  });
  add('search', 'title-lone-surrogate', 'an unpaired surrogate is removed', {
    'items': [
      _book({'title': 'ab\ud800cd'}),
    ],
  });
  add(
    'search',
    'title-noncharacters',
    'noncharacters and tag characters are removed',
    {
      'items': [
        _book({'title': 'a\ufdd0b\u{FFFFE}c\u{E0001}d'}),
      ],
    },
  );
  add('search', 'duration-float-integral', 'an integral double is accepted', {
    'items': [
      _book({'durationSeconds': 60.0}),
    ],
  });
  add('search', 'duration-fraction', 'a fractional duration is dropped', {
    'items': [
      _book({'durationSeconds': 60.5}),
    ],
  });
  add('search', 'duration-negative', 'a negative duration is dropped', {
    'items': [
      _book({'durationSeconds': -1}),
    ],
  });
  add('search', 'duration-max', 'a duration of one year is kept', {
    'items': [
      _book({'durationSeconds': 31536000}),
    ],
  });
  add('search', 'duration-over', 'a duration over one year is dropped', {
    'items': [
      _book({'durationSeconds': 31536001}),
    ],
  });
  add('search', 'duration-string', 'a string duration is wrong-type', {
    'items': [
      _book({'durationSeconds': '60'}),
    ],
  });
  add('search', 'duration-huge', 'an integer beyond 2^53-1 is out of range', {
    'items': [
      _book({'durationSeconds': 9007199254740993}),
    ],
  });
  add('search', 'cover-http', 'an http cover is dropped', {
    'items': [
      _book({'coverUrl': 'http://covers.example.org/a.jpg'}),
    ],
  });
  add('search', 'cover-userinfo', 'a cover with user info is dropped', {
    'items': [
      _book({'coverUrl': 'https://u:p@covers.example.org/a.jpg'}),
    ],
  });
  add('search', 'cover-ip', 'a cover on an IP literal is dropped', {
    'items': [
      _book({'coverUrl': 'https://127.0.0.1/a.jpg'}),
    ],
  });
  add(
    'search',
    'cover-single-label',
    'a cover on a single-label host is refused',
    {
      'items': [
        _book({'coverUrl': 'https://intranet/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-special-use',
    'a cover under a special-use top level is refused',
    {
      'items': [
        _book({'coverUrl': 'https://printer.local/a.jpg'}),
      ],
    },
  );
  add('search', 'cover-test-tld', 'a cover under .test is allowed', {
    'items': [
      _book({'coverUrl': 'https://covers.store.test/a.jpg'}),
    ],
  });
  add(
    'search',
    'cover-port',
    'a cover on another port is dropped, port 443 is kept',
    {
      'items': [
        _book({'id': 'a', 'coverUrl': 'https://covers.example.org:8443/a.jpg'}),
        _book({'id': 'b', 'coverUrl': 'https://covers.example.org:443/a.jpg'}),
      ],
    },
  );
  add('search', 'cover-space', 'a cover with whitespace is dropped', {
    'items': [
      _book({'coverUrl': 'https://covers.example.org/a b.jpg'}),
    ],
  });
  add('search', 'cover-non-ascii', 'a cover with non-ASCII text is dropped', {
    'items': [
      _book({'coverUrl': 'https://covers.example.org/\u00e9.jpg'}),
    ],
  });
  add('search', 'cover-backslash', 'a cover with a backslash is dropped', {
    'items': [
      _book({'coverUrl': 'https://covers.example.org\\a.jpg'}),
    ],
  });
  add(
    'search',
    'cover-too-long',
    'a cover URL over 2048 characters is too-long',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org/${'a' * 2040}'}),
      ],
    },
  );
  add('search', 'cover-uppercase-scheme', 'the scheme is matched in any case', {
    'items': [
      _book({'coverUrl': 'HTTPS://covers.example.org/A.jpg'}),
    ],
  });
  add(
    'search',
    'cover-trailing-dot',
    'one trailing dot of the host is removed',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org./a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-percent-host',
    'a percent escape in the host is dropped',
    {
      'items': [
        _book({'coverUrl': 'https://covers%2eexample.org/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-query-kept',
    'the query is kept and the fragment dropped',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org/a.jpg?s=1&t=2#x'}),
      ],
    },
  );
  add(
    'search',
    'cover-port-empty',
    'a cover with an empty port is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org:/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-port-leading-zero',
    'a port with a leading zero is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org:0443/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-port-letters',
    'a non-numeric port is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org:abc/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-port-huge',
    'a port over 65535 is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org:99999/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-ipv6',
    'an IPv6 literal is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://[::1]/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-no-path',
    'a URL with no path is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org'}),
      ],
    },
  );
  add(
    'search',
    'cover-no-authority',
    'a URL without // after the scheme is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https:covers.example.org/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-empty-host',
    'an empty host is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https:///a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-empty-label',
    'an empty host label is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://covers..example.org/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-leading-dot',
    'a leading dot in the host is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://.covers.example.org/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-double-trailing-dot',
    'two trailing dots is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org../a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-bad-percent-path',
    'a malformed percent escape in the path is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org/%zz'}),
      ],
    },
  );
  add(
    'search',
    'cover-good-percent-path',
    'a valid percent escape in the path is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org/a%20b.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-brace-in-path',
    'characters Dart percent-encodes is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org/a{b}.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-mixed-case-host',
    'a host in mixed case is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://CoVeRs.ExAmPlE.org/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-idn-host',
    'an A-label host is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://xn--bcher-kva.example.org/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-query-only',
    'a query with no path is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org?x=1'}),
      ],
    },
  );
  add(
    'search',
    'cover-other-scheme',
    'a scheme other than https is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'ftp://covers.example.org/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-no-scheme',
    'a scheme-relative URL is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': '//covers.example.org/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-relative',
    'a relative path is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': '/covers/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-empty',
    'an empty string is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': ''}),
      ],
    },
  );
  add(
    'search',
    'cover-userinfo-empty',
    'an empty user info is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://@covers.example.org/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-at-in-query',
    'an @ after the authority is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org/a?u=a@b'}),
      ],
    },
  );
  add(
    'search',
    'cover-numeric-last-label',
    'a numeric last label is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.123/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-long-label',
    'a label over 63 characters is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://${'a' * 64}.example.org/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-underscore-host',
    'an underscore in a label is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': 'https://my_covers.example.org/a.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-escape-unreserved',
    'escapes of unreserved characters and of others is dropped or kept as the app decides',
    {
      'items': [
        _book({
          'coverUrl': r'https://covers.example.org/%7e%41%2f%2F%e2%82%ac.jpg',
        }),
      ],
    },
  );
  add(
    'search',
    'cover-escape-query',
    'query characters is dropped or kept as the app decides',
    {
      'items': [
        _book({
          'coverUrl':
              r'https://covers.example.org/a?x=%7e&y=%2f&z=[1]&w=^|"<>`{}',
        }),
      ],
    },
  );
  add(
    'search',
    'cover-dot-segments',
    'dot segments in the path is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': r'https://covers.example.org/a/./b/../c.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-caret-pipe-path',
    'path characters Dart encodes is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': r'https://covers.example.org/a^b|c"d<e>f`g.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-keep-subdelims',
    'path characters that stay as written is dropped or kept as the app decides',
    {
      'items': [
        _book({
          'coverUrl': r'''https://covers.example.org/a!$&'()*+,;=:@b.jpg''',
        }),
      ],
    },
  );
  add(
    'search',
    'cover-double-slash',
    'empty path segments is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': r'https://covers.example.org//a//b.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-fragment-only-hash',
    'an empty fragment is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': r'https://covers.example.org/a.jpg#'}),
      ],
    },
  );
  add(
    'search',
    'cover-query-after-fragment-chars',
    'a second question mark in the query is dropped or kept as the app decides',
    {
      'items': [
        _book({'coverUrl': r'https://covers.example.org/a.jpg?q=1?2'}),
      ],
    },
  );
  add(
    'search',
    'cover-dot-segments-above-root',
    'dot segments that climb above the root are dropped',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org/../a/../../b.jpg'}),
      ],
    },
  );
  add(
    'search',
    'cover-percent-lowercase-hex',
    'hex digits of an escape are put in upper case',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org/%c3%a9%5f.jpg'}),
      ],
    },
  );
  void tags(
    String name,
    String description,
    Object? tags, {
    String contract = 'search',
    bool allowed = true,
  }) => add(contract, 'tags-$name', description, switch (contract) {
    'search' => {
      'items': [
        _book({'tags': tags}),
      ],
    },
    'metadata' => [
      _book({'tags': tags, 'confidence': 0.5}),
    ],
    _ => _book({'tags': tags}),
  }, allowed ? {'itemTagsAllowed': true} : {});
  tags('kept', 'three tags are kept in the order given', [
    'M4B',
    '64 kbps',
    'Full cast',
  ]);
  tags('details', 'details keep the tags of the item', [
    'M4B',
  ], contract: 'details');
  tags('metadata', 'a metadata candidate keeps the tags of the item', [
    'MP3',
  ], contract: 'metadata');
  tags('older-api', 'below API 1.4 the field is dropped and the item kept', [
    'M4B',
  ], allowed: false);
  tags('null', 'null is absent', null);
  tags(
    'null-older-api',
    'null is absent below API 1.4 too',
    null,
    allowed: false,
  );
  tags('empty-list', 'an empty list is no tag', <Object?>[]);
  tags('not-a-list', 'a string is not a list', 'M4B');
  tags('four', 'the fourth good tag is cut', ['A1', 'B2', 'C3', 'D4', 'E5']);
  tags('bad-ones-do-not-count', 'dropped tags leave room for good ones', [
    '',
    'Owned',
    r'$5',
    7,
    'M4B',
    'MP3',
    'Unabridged',
  ]);
  tags('sixteen', '16 code points are kept', ['1234567890123456']);
  tags('seventeen', '17 code points are dropped, not cut', [
    '12345678901234567',
    'M4B',
  ]);
  tags('sixteen-emoji', 'length counts code points', [_rep('\u{1f3a7}', 16)]);
  tags('huge', 'a huge tag is dropped unread', [_rep('a', 100000)]);
  tags('cleaned', 'line breaks, bidi and zero-width characters go', [
    ' M4B\n',
    '\u202eMP3\u200b',
    'Full\tcast\u0007',
  ]);
  tags('only-invisible', 'a tag of invisible characters is empty', [
    '\u200b\u202e',
    '   ',
  ]);
  tags('duplicates', 'duplicates go, ignoring case and full width', [
    'M4B',
    'm4b',
    'Ｍ４Ｂ',
    'ÉTÉ',
    'été',
  ]);
  tags('wrong-types', 'only strings are tags', [
    1,
    null,
    true,
    ['M4B'],
    {'text': 'M4B'},
    'MP3',
  ]);
  for (final (name, words) in [
    ('play', ['Play', 'PLAY', 'play!']),
    (
      'owned',
      ['Owned', 'owned', '✓ Owned', 'Ｏｗｎｅｄ', 'Ow\u200bned', 'Owne\u0301d'],
    ),
    ('library', ['In library', 'In  your-library', 'in your library']),
    ('free', ['Free', 'Free text', 'FREE-TEXT']),
    ('credits', ['1 credit', '2 Credits', '3credits', 'Credit']),
  ]) {
    tags('reserved-$name', 'a tag of the app itself is dropped', words);
  }
  tags('reserved-inside', 'the words of the app inside a longer tag are kept', [
    'Free verse',
    'Radio play',
    'Library copy',
  ]);
  for (final (name, words) in [
    ('signs', [r'$5', '5 €', '£', '৳ 200', '＄5', '₿1']),
    ('words', ['5 dollars', 'Half price', 'Euro 5', '99 cents']),
    ('codes', ['USD 5', '5eur', 'GBP']),
    ('beside-digit', ['99 kr', 'Rs. 99', '20 zł', '99Kč']),
    ('amounts', ['9.99', '4,50', '１.００']),
  ]) {
    tags('price-$name', 'a tag that names a price is dropped', words);
  }
  tags('price-lookalikes', 'numbers and words that are no price are kept', [
    '5.1',
    'All ages',
    'KR',
  ]);
  add('search', 'cover-number', 'a numeric cover is wrong-type', {
    'items': [
      _book({'coverUrl': 5}),
    ],
  });
  add(
    'search',
    'cover-allowlist-required',
    'with coverUrlsMustBeAllowlisted an off-list cover is dropped',
    {
      'items': [
        _book({'coverUrl': 'https://covers.example.org/a.jpg'}),
      ],
    },
    {'coverUrlsMustBeAllowlisted': true},
  );
  add('search', 'availability-owned', 'owned is accepted', {
    'items': [
      _book({'availability': 'owned'}),
    ],
  });
  add(
    'search',
    'availability-unknown-string',
    'an unknown availability string drops the item',
    {
      'items': [
        _book({'availability': 'rent'}),
      ],
    },
  );
  add('search', 'availability-missing', 'availability is required', {
    'items': [
      {'id': 'a', 'title': 'T', 'authors': <Object?>[]},
    ],
  });
  add('search', 'availability-price', 'a price drops the item as unsupported', {
    'items': [
      _book({
        'availability': {'price': 5.0},
      }),
    ],
  });
  add('search', 'availability-credits-zero', 'zero credits is out of range', {
    'items': [
      _book({
        'availability': {'credits': 0},
      }),
    ],
  });
  add('search', 'availability-credits-max', '1000 credits is kept', {
    'items': [
      _book({
        'availability': {'credits': 1000},
      }),
    ],
  });
  add('search', 'availability-credits-over', '1001 credits is out of range', {
    'items': [
      _book({
        'availability': {'credits': 1001},
      }),
    ],
  });
  add('search', 'availability-credits-string', 'string credits is wrong-type', {
    'items': [
      _book({
        'availability': {'credits': '2'},
      }),
    ],
  });
  add(
    'search',
    'availability-credits-fraction',
    'fractional credits is out of range',
    {
      'items': [
        _book({
          'availability': {'credits': 1.5},
        }),
      ],
    },
  );
  add(
    'search',
    'availability-empty-object',
    'an empty availability object is unknown',
    {
      'items': [
        _book({'availability': <String, Object?>{}}),
      ],
    },
  );
  add('search', 'availability-list', 'a list availability is wrong-type', {
    'items': [
      _book({'availability': <Object?>[]}),
    ],
  });
  add('search', 'availability-number', 'a numeric availability is wrong-type', {
    'items': [
      _book({'availability': 3}),
    ],
  });
  add(
    'search',
    'next-page-invalid',
    'an invalid next-page token is dropped and reported',
    {'items': books(1), 'nextPage': ' p2'},
  );
  add('search', 'next-page-number', 'a numeric next-page token is wrong-type', {
    'items': books(1),
    'nextPage': 2,
  });
  add('search', 'next-page-empty', 'an empty next-page token is invalid', {
    'items': books(1),
    'nextPage': '',
  });
  add('search', 'next-page-null', 'a null next-page token is absent', {
    'items': books(1),
    'nextPage': null,
  });
  add('search', 'next-page-512', 'a 512 character next-page token is kept', {
    'items': books(1),
    'nextPage': _rep('t', 512),
  });
  add('search', 'next-page-513', 'a 513 character next-page token is dropped', {
    'items': books(1),
    'nextPage': _rep('t', 513),
  });
  add('search', 'hundred-items', 'exactly 100 items are all kept', {
    'items': books(100),
  });
  add(
    'search',
    'over-hundred-items',
    'items beyond 100 are cut and reported once',
    {'items': books(130)},
  );
  add('search', 'dropped-do-not-count', 'dropped items do not use up the 100', {
    'items': [
      for (var i = 0; i < 105; i++)
        if (i < 5) {'id': 'x$i'} else _book({'id': 'B$i'}),
    ],
  });
  add('search', 'extra-fields-ignored', 'unknown fields are ignored', {
    'items': [
      _book({
        'rating': 5,
        'nested': {'a': 1},
      }),
    ],
    'total': 99,
  });
  add('search', 'many-issues', 'issues beyond 100 are counted, not listed', {
    'items': [
      for (var i = 0; i < 120; i++) _book({'id': 'B$i', 'durationSeconds': -1}),
    ],
  });
  add('search', 'null-optionals', 'null counts as absent for optional fields', {
    'items': [
      _book({'narrators': null, 'durationSeconds': null, 'coverUrl': null}),
    ],
  });

  // ---- details ----
  add('details', 'minimal', 'the item fields alone are valid details', _book());
  add(
    'details',
    'all-fields',
    'every details field is read and typed',
    _book({
      'description': 'A vampire\r\nstory.\nSecond line.',
      'publisher': 'Mock Audio',
      'releaseDate': '2020-05-17',
      'language': 'EN-us',
      'series': {'name': 'Austen Collection', 'position': 1.5},
      'chapters': [
        {'title': 'Part 1', 'durationSeconds': 10},
        {'title': 'Part 2'},
      ],
      'sampleUrl': 'https://api.example.org/samples/1.mp3',
      'sizeBytes': 3000003,
      'acquireMethods': ['free', 'credit', 'credit', 'rent'],
    }),
    {'expectedId': 'B001'},
  );
  add('details', 'not-an-object', 'a list is rejected', <Object?>[]);
  add('details', 'null-result', 'null is rejected', null);
  add(
    'details',
    'missing-title',
    'a missing required item field rejects the whole result',
    {'id': 'a', 'authors': <Object?>[], 'availability': 'free'},
  );
  add(
    'details',
    'bad-id',
    'an invalid id rejects the whole result',
    _book({'id': ''}),
  );
  add(
    'details',
    'id-mismatch',
    'details for another id are rejected',
    _book(),
    {'expectedId': 'other'},
  );
  add(
    'details',
    'id-match',
    'details for the requested id are accepted',
    _book(),
    {'expectedId': 'B001'},
  );
  add(
    'details',
    'description-multiline',
    'line breaks are kept in a description',
    _book({'description': 'a\r\nb\rc\nd\te'}),
  );
  add(
    'details',
    'description-truncated',
    'an over-long description is cut and reported',
    _book({'description': _rep('word ', 2500)}),
  );
  add(
    'details',
    'description-huge',
    'a very long description is cut at the raw bound',
    _book({'description': _rep('x', 90000)}),
  );
  add(
    'details',
    'description-blank',
    'a blank description is dropped',
    _book({'description': ' \n '}),
  );
  add(
    'details',
    'description-number',
    'a numeric description is dropped',
    _book({'description': 4}),
  );
  add(
    'details',
    'publisher-too-long',
    'an over-long publisher is dropped',
    _book({'publisher': _rep('p', 201)}),
  );
  add(
    'details',
    'release-year',
    'a year alone is kept as a year',
    _book({'releaseDate': '1897'}),
  );
  add(
    'details',
    'release-month',
    'a year and month are kept',
    _book({'releaseDate': '1897-05'}),
  );
  add(
    'details',
    'release-leap-day',
    'a leap day is valid',
    _book({'releaseDate': '2024-02-29'}),
  );
  add(
    'details',
    'release-not-leap',
    '29 February of a common year is invalid',
    _book({'releaseDate': '2023-02-29'}),
  );
  add(
    'details',
    'release-month-13',
    'month 13 is invalid',
    _book({'releaseDate': '2020-13-01'}),
  );
  add(
    'details',
    'release-year-999',
    'year 999 is out of range',
    _book({'releaseDate': '0999'}),
  );
  add(
    'details',
    'release-year-3000',
    'year 3000 is out of range',
    _book({'releaseDate': '3000-01-01'}),
  );
  add(
    'details',
    'release-text',
    'free text is invalid',
    _book({'releaseDate': 'May 2020'}),
  );
  add(
    'details',
    'release-number',
    'a number is wrong-type',
    _book({'releaseDate': 2020}),
  );
  add(
    'details',
    'language-canonical',
    'language tags are put in canonical case',
    _book({'language': 'zh-hans-cn'}),
  );
  add(
    'details',
    'language-variant',
    'a variant subtag is kept in lower case',
    _book({'language': 'de-DE-1996'}),
  );
  add(
    'details',
    'language-invalid',
    'a bad tag is dropped',
    _book({'language': 'english'}),
  );
  add(
    'details',
    'language-extension',
    'extension tags are not accepted',
    _book({'language': 'en-u-ca-gregory'}),
  );
  add(
    'details',
    'language-too-long',
    'a tag over 35 characters is dropped',
    _book({'language': 'en-${'abcdefgh-' * 4}abcdefgh'}),
  );
  add(
    'details',
    'language-number',
    'a numeric language is wrong-type',
    _book({'language': 1}),
  );
  add(
    'details',
    'series-ok',
    'a series with a position is kept',
    _book({
      'series': {'name': 'S', 'position': 100000},
    }),
  );
  add(
    'details',
    'series-position-over',
    'a series position over 100000 is dropped alone',
    _book({
      'series': {'name': 'S', 'position': 100001},
    }),
  );
  add(
    'details',
    'series-no-name',
    'a series without a name is dropped',
    _book({
      'series': {'position': 1},
    }),
  );
  add(
    'details',
    'series-not-object',
    'a series that is not an object is dropped',
    _book({'series': 'S'}),
  );
  add(
    'details',
    'series-bad-position-type',
    'a string position is dropped, the series kept',
    _book({
      'series': {'name': 'S', 'position': '1'},
    }),
  );
  add(
    'details',
    'chapters-ok',
    'chapters are kept in order',
    _book({
      'chapters': [
        {'title': 'A', 'durationSeconds': 5},
        {'title': 'B'},
      ],
    }),
  );
  add(
    'details',
    'chapters-one-bad',
    'one bad chapter drops the whole list',
    _book({
      'chapters': [
        {'title': 'A'},
        {'durationSeconds': 5},
      ],
    }),
  );
  add(
    'details',
    'chapters-not-object',
    'a chapter that is not an object drops the list',
    _book({
      'chapters': ['A'],
    }),
  );
  add(
    'details',
    'chapters-bad-duration',
    'a bad chapter duration is dropped, the chapter kept',
    _book({
      'chapters': [
        {'title': 'A', 'durationSeconds': -5},
      ],
    }),
  );
  add(
    'details',
    'chapters-too-many',
    'more than 1000 chapters drop the list',
    _book({
      'chapters': [
        for (var i = 0; i < 1001; i++) {'title': 'C$i'},
      ],
    }),
  );
  add(
    'details',
    'chapters-not-list',
    'chapters that is not a list is dropped',
    _book({'chapters': 'x'}),
  );
  add(
    'details',
    'sample-on-allowlist',
    'a sample on the allowlist is kept',
    _book({'sampleUrl': 'https://files.archive.org/s.mp3'}),
  );
  add(
    'details',
    'sample-off-allowlist',
    'a sample off the allowlist is dropped',
    _book({'sampleUrl': 'https://evil.example.net/s.mp3'}),
  );
  add(
    'details',
    'sample-single-level-wildcard',
    'a single-level wildcard does not match two labels',
    _book({'sampleUrl': 'https://a.b.archive.org/s.mp3'}),
  );
  add(
    'details',
    'sample-http',
    'an http sample is dropped',
    _book({'sampleUrl': 'http://librivox.org/s.mp3'}),
  );
  add(
    'details',
    'size-negative',
    'a negative size is dropped',
    _book({'sizeBytes': -1}),
  );
  add('details', 'size-zero', 'zero is a valid size', _book({'sizeBytes': 0}));
  add(
    'details',
    'size-max-safe',
    '2^53-1 is a valid size',
    _book({'sizeBytes': 9007199254740991}),
  );
  add(
    'details',
    'size-fraction',
    'a fractional size is dropped',
    _book({'sizeBytes': 1.5}),
  );
  add(
    'details',
    'acquire-methods-many',
    'only the first 16 acquire methods are read',
    _book({
      'acquireMethods': [for (var i = 0; i < 16; i++) 'x', 'credit'],
    }),
  );
  add(
    'details',
    'acquire-methods-not-list',
    'acquireMethods that is not a list is dropped',
    _book({'acquireMethods': 'free'}),
  );
  add(
    'details',
    'optional-issues-stack',
    'several dropped fields are all reported',
    _book({
      'releaseDate': 'x',
      'language': 'x',
      'sizeBytes': -1,
      'sampleUrl': 'http://x.test/a',
    }),
  );

  // ---- metadata ----
  add(
    'metadata',
    'valid',
    'candidates are ordered by confidence, ties keep plugin order',
    [
      _book({'id': 'a', 'confidence': 0.5}),
      _book({'id': 'b', 'confidence': 0.9}),
      _book({'id': 'c', 'confidence': 0.5}),
    ],
  );
  add('metadata', 'empty', 'an empty list is a valid answer', <Object?>[]);
  add('metadata', 'not-a-list', 'an object is rejected', {
    'items': <Object?>[],
  });
  add('metadata', 'null-result', 'null is rejected as missing', null);
  add(
    'metadata',
    'missing-confidence',
    'a candidate without confidence is dropped',
    [_book()],
  );
  add('metadata', 'confidence-range', 'confidence outside 0..1 is dropped', [
    _book({'id': 'a', 'confidence': 1.01}),
    _book({'id': 'b', 'confidence': -0.01}),
    _book({'id': 'c', 'confidence': 0}),
    _book({'id': 'd', 'confidence': 1}),
  ]);
  add('metadata', 'confidence-string', 'a string confidence is dropped', [
    _book({'confidence': '0.5'}),
  ]);
  add('metadata', 'duplicate-id', 'a repeated id is dropped', [
    _book({'id': 'a', 'confidence': 0.4}),
    _book({'id': 'a', 'confidence': 0.9}),
  ]);
  add('metadata', 'over-ten', 'candidates beyond 10 are cut before ordering', [
    for (var i = 0; i < 12; i++) _book({'id': 'm$i', 'confidence': i / 12}),
  ]);
  add('metadata', 'details-fields', 'details fields are read on a candidate', [
    _book({
      'confidence': 0.7,
      'releaseDate': '2020',
      'chapters': [
        {'title': 'A'},
      ],
      'sampleUrl': 'https://librivox.org/s.mp3',
    }),
  ]);
  add(
    'metadata',
    'not-an-object-entry',
    'an entry that is not an object is dropped',
    [
      'x',
      _book({'confidence': 0.2}),
    ],
  );

  // ---- account ----
  add('account', 'signed-out', 'a signed-out summary carries nothing else', {
    'signedIn': false,
    'displayName': 'Ann',
    'creditBalance': 5,
  });
  add('account', 'signed-in', 'a signed-in summary keeps its fields', {
    'signedIn': true,
    'displayName': ' Ann Reader ',
    'creditBalance': 3,
    'ownedCount': 7,
  });
  add('account', 'signed-in-minimal', 'only signedIn is required', {
    'signedIn': true,
  });
  add('account', 'not-an-object', 'a list is rejected', <Object?>[]);
  add('account', 'missing-signed-in', 'signedIn is required', {
    'displayName': 'x',
  });
  add('account', 'signed-in-string', 'signedIn must be a boolean', {
    'signedIn': 'true',
  });
  add(
    'account',
    'bad-optionals',
    'bad optional fields are dropped one by one',
    {
      'signedIn': true,
      'displayName': 5,
      'creditBalance': -1,
      'ownedCount': 1.5,
    },
  );
  add(
    'account',
    'display-name-too-long',
    'a display name over 200 code points is dropped',
    {'signedIn': true, 'displayName': _rep('n', 201)},
  );
  add(
    'account',
    'balance-float-integral',
    'an integral double balance is accepted',
    {'signedIn': true, 'creditBalance': 4.0},
  );
  add('account', 'balance-huge', 'a balance beyond 2^53-1 is out of range', {
    'signedIn': true,
    'creditBalance': 9007199254740993,
  });

  // ---- acquire ----
  add('acquire', 'owned', 'owned is accepted', {'status': 'owned'});
  add('acquire', 'pending', 'pending is accepted', {'status': 'pending'});
  add(
    'acquire',
    'extra-fields-ignored',
    'a cost or balance in the result is ignored',
    {'status': 'owned', 'creditsSpent': 5},
  );
  add('acquire', 'unknown-status', 'any other status is rejected', {
    'status': 'failed',
  });
  add(
    'acquire',
    'missing-status',
    'a missing status is rejected',
    <String, Object?>{},
  );
  add('acquire', 'status-number', 'a numeric status is rejected', {
    'status': 1,
  });
  add('acquire', 'not-an-object', 'a string result is rejected', 'owned');
  add('acquire', 'null-result', 'null is rejected', null);

  // ---- sign-in ----
  add('sign-in', 'nothing', 'signIn may resolve to nothing', null);
  add('sign-in', 'summary', 'signIn may resolve to an account summary', {
    'signedIn': true,
    'creditBalance': 2,
  });
  add('sign-in', 'bad-summary', 'a summary that is not valid is rejected', {
    'signedIn': 1,
  });

  // ---- download ----
  add('download', 'plain', 'a plain descriptor is valid', _descriptor());
  add('download', 'full', 'every file field and the chapters are read', {
    'files': [
      _file({
        'url': 'https://API.Example.org/audio/1.mp3?sig=abc#frag',
        'mimeType': 'Audio/MPEG',
        'sha256': 'ABCDEF0123456789' * 4,
        'headers': {'X-Token': 'secret value', 'Authorization': 'Bearer abc'},
      }),
      _file({'url': 'https://api.example.org/audio/2.mp3', 'sizeBytes': 2000}),
    ],
    'chapters': [
      {'title': 'One', 'durationSeconds': 60},
    ],
    'expiresAt': '2027-01-01T00:00:00+01:00',
  });
  add(
    'download',
    'not-an-object',
    'a list is rejected as invalid-descriptor',
    <Object?>[],
  );
  add('download', 'null-result', 'null is rejected as missing', null);
  add('download', 'missing-files', 'files is required', <String, Object?>{});
  add('download', 'files-not-list', 'files must be a list', {'files': 'x'});
  add('download', 'files-empty', 'an empty file list is rejected', {
    'files': <Object?>[],
  });
  add('download', 'files-too-many', 'more than 1000 files are rejected', {
    'files': [
      for (var i = 0; i < 1001; i++)
        _file({'url': 'https://api.example.org/a/$i'}),
    ],
  });
  add(
    'download',
    'file-not-object',
    'a file that is not an object is rejected',
    {
      'files': ['x'],
    },
  );
  add('download', 'url-missing', 'a file needs a url', {
    'files': [
      {'sizeBytes': 1, 'mimeType': 'audio/mpeg'},
    ],
  });
  add(
    'download',
    'url-off-allowlist',
    'a file URL off the allowlist is rejected',
    {
      'files': [
        _file({'url': 'https://evil.example.net/a.mp3'}),
      ],
    },
  );
  add('download', 'url-http', 'an http file URL is rejected', {
    'files': [
      _file({'url': 'http://api.example.org/a.mp3'}),
    ],
  });
  add('download', 'url-duplicate', 'two files with one URL are rejected', {
    'files': [_file(), _file()],
  });
  add(
    'download',
    'url-duplicate-fragment',
    'URLs that differ only by fragment are the same URL',
    {
      'files': [
        _file({'url': 'https://api.example.org/a.mp3#1'}),
        _file({'url': 'https://api.example.org/a.mp3#2'}),
      ],
    },
  );
  add('download', 'size-missing', 'sizeBytes is required', {
    'files': [
      {'url': 'https://api.example.org/a.mp3', 'mimeType': 'audio/mpeg'},
    ],
  });
  add('download', 'size-zero', 'a zero size is out of range', {
    'files': [
      _file({'sizeBytes': 0}),
    ],
  });
  add('download', 'size-string', 'a string size is wrong-type', {
    'files': [
      _file({'sizeBytes': '10'}),
    ],
  });
  add('download', 'size-max', 'a file of 64 GiB is valid', {
    'files': [
      _file({'sizeBytes': 68719476736}),
    ],
  });
  add('download', 'size-over', 'a file over 64 GiB is rejected', {
    'files': [
      _file({'sizeBytes': 68719476737}),
    ],
  });
  add(
    'download',
    'size-total-over',
    'sizes that add up beyond 64 GiB are rejected',
    {
      'files': [
        _file({'sizeBytes': 68719476736}),
        _file({'url': 'https://api.example.org/b.mp3', 'sizeBytes': 1}),
      ],
    },
  );
  add('download', 'mime-missing', 'mimeType is required', {
    'files': [
      {'url': 'https://api.example.org/a.mp3', 'sizeBytes': 1},
    ],
  });
  add(
    'download',
    'mime-parameters',
    'a MIME type with parameters is rejected',
    {
      'files': [
        _file({'mimeType': 'audio/mpeg; charset=utf-8'}),
      ],
    },
  );
  add(
    'download',
    'mime-no-subtype',
    'a MIME type without a subtype is rejected',
    {
      'files': [
        _file({'mimeType': 'audio'}),
      ],
    },
  );
  add(
    'download',
    'mime-too-long',
    'a MIME type over 255 characters is too-long',
    {
      'files': [
        _file({'mimeType': 'audio/${'a' * 251}'}),
      ],
    },
  );
  add('download', 'mime-number', 'a numeric MIME type is wrong-type', {
    'files': [
      _file({'mimeType': 5}),
    ],
  });
  add('download', 'sha-short', 'a short hash is rejected', {
    'files': [
      _file({'sha256': 'abc'}),
    ],
  });
  add('download', 'sha-not-hex', 'a hash with a non-hex digit is rejected', {
    'files': [
      _file({'sha256': 'g' * 64}),
    ],
  });
  add('download', 'sha-number', 'a numeric hash is wrong-type', {
    'files': [
      _file({'sha256': 5}),
    ],
  });
  add('download', 'headers-lowercased', 'header names are kept in lower case', {
    'files': [
      _file({
        'headers': {'X-A': 'b'},
      }),
    ],
  });
  add('download', 'headers-forbidden', 'a host-owned header is rejected', {
    'files': [
      _file({
        'headers': {'Range': 'bytes=0-1'},
      }),
    ],
  });
  add('download', 'headers-proxy', 'a proxy-* header is rejected', {
    'files': [
      _file({
        'headers': {'Proxy-Authorization': 'x'},
      }),
    ],
  });
  add(
    'download',
    'headers-allowed-credentials',
    'Authorization, Cookie and User-Agent are allowed',
    {
      'files': [
        _file({
          'headers': {
            'Authorization': 'Bearer t',
            'Cookie': 'a=b',
            'User-Agent': 'x',
          },
        }),
      ],
    },
  );
  add(
    'download',
    'headers-bad-name',
    'a header name with a space is rejected',
    {
      'files': [
        _file({
          'headers': {'X A': 'b'},
        }),
      ],
    },
  );
  add('download', 'headers-empty-name', 'an empty header name is rejected', {
    'files': [
      _file({
        'headers': {'': 'b'},
      }),
    ],
  });
  add(
    'download',
    'headers-bad-value',
    'a header value with a control character is rejected',
    {
      'files': [
        _file({
          'headers': {'x-a': 'b\u0001c'},
        }),
      ],
    },
  );
  add(
    'download',
    'headers-value-edge-space',
    'a header value with a leading space is rejected',
    {
      'files': [
        _file({
          'headers': {'x-a': ' b'},
        }),
      ],
    },
  );
  add('download', 'headers-empty-value', 'an empty header value is rejected', {
    'files': [
      _file({
        'headers': {'x-a': ''},
      }),
    ],
  });
  add(
    'download',
    'headers-number-value',
    'a non-string header value is rejected',
    {
      'files': [
        _file({
          'headers': {'x-a': 1},
        }),
      ],
    },
  );
  add(
    'download',
    'headers-null-value',
    'a null header value is rejected as missing',
    {
      'files': [
        _file({
          'headers': {'x-a': null},
        }),
      ],
    },
  );
  add(
    'download',
    'headers-duplicate',
    'header names that differ only by case are rejected',
    {
      'files': [
        _file({
          'headers': {'X-A': 'b', 'x-a': 'c'},
        }),
      ],
    },
  );
  add('download', 'headers-too-many', 'more than 16 headers are rejected', {
    'files': [
      _file({
        'headers': {for (var i = 0; i < 17; i++) 'x-h$i': 'v'},
      }),
    ],
  });
  add('download', 'headers-sixteen', '16 headers are accepted', {
    'files': [
      _file({
        'headers': {for (var i = 0; i < 16; i++) 'x-h$i': 'v'},
      }),
    ],
  });
  add('download', 'headers-not-object', 'headers that is a list is rejected', {
    'files': [
      _file({'headers': <Object?>[]}),
    ],
  });
  add(
    'download',
    'headers-value-too-long',
    'a header value over 4096 characters is too-long',
    {
      'files': [
        _file({
          'headers': {'x-a': 'v' * 4097},
        }),
      ],
    },
  );
  add(
    'download',
    'headers-name-too-long',
    'a header name over 64 characters is too-long',
    {
      'files': [
        _file({
          'headers': {'x' * 65: 'v'},
        }),
      ],
    },
  );
  add(
    'download',
    'expires-past',
    'an expiry in the past is accepted',
    _descriptor({'expiresAt': '2001-01-01T00:00:00Z'}),
  );
  add(
    'download',
    'expires-fraction',
    'fractions are cut to milliseconds',
    _descriptor({'expiresAt': '2027-01-01T00:00:00.123456789Z'}),
  );
  add(
    'download',
    'expires-no-zone',
    'a timestamp without a zone is rejected',
    _descriptor({'expiresAt': '2027-01-01T00:00:00'}),
  );
  add(
    'download',
    'expires-number',
    'a numeric expiry is wrong-type',
    _descriptor({'expiresAt': 1798761600}),
  );
  add(
    'download',
    'expires-hour-24',
    'hour 24 is rejected',
    _descriptor({'expiresAt': '2027-01-01T24:00:00Z'}),
  );
  add(
    'download',
    'expires-second-60',
    'second 60 is rejected',
    _descriptor({'expiresAt': '2027-01-01T00:00:60Z'}),
  );
  add(
    'download',
    'expires-feb-30',
    'an impossible date is rejected',
    _descriptor({'expiresAt': '2027-02-30T00:00:00Z'}),
  );
  add(
    'download',
    'expires-year-3000',
    'year 3000 is rejected',
    _descriptor({'expiresAt': '3000-01-01T00:00:00Z'}),
  );
  add(
    'download',
    'expires-offset',
    'an offset is applied',
    _descriptor({'expiresAt': '2027-01-01T05:30:00-02:15'}),
  );
  add(
    'download',
    'expires-bad-offset',
    'an offset of 24 hours is rejected',
    _descriptor({'expiresAt': '2027-01-01T00:00:00+24:00'}),
  );
  add(
    'download',
    'chapters-dropped',
    'a bad chapter list is dropped, the descriptor kept',
    _descriptor({
      'chapters': [
        {'durationSeconds': 1},
      ],
    }),
  );
  add(
    'download',
    'key-aes128',
    'an aes-128-ctr key with a book IV',
    _descriptor({
      'contentKey': {'scheme': 'aes-128-ctr', 'key': _key16, 'iv': _iv16},
    }),
  );
  add(
    'download',
    'key-aes256ctr',
    'an aes-256-ctr key',
    _descriptor({
      'contentKey': {'scheme': 'aes-256-ctr', 'key': _key32, 'iv': _iv16},
    }),
  );
  add(
    'download',
    'key-gcm',
    'an aes-256-gcm key; files carry the 16 byte tag',
    _descriptor({
      'files': [
        _file({'sizeBytes': 17}),
      ],
      'contentKey': {'scheme': 'aes-256-gcm', 'key': _key32, 'iv': _iv12},
    }),
  );
  add(
    'download',
    'key-gcm-too-small',
    'a gcm file must be at least 17 bytes',
    _descriptor({
      'files': [
        _file({'sizeBytes': 16}),
      ],
      'contentKey': {'scheme': 'aes-256-gcm', 'key': _key32, 'iv': _iv12},
    }),
  );
  add(
    'download',
    'key-null',
    'a null contentKey means plain files',
    _descriptor({'contentKey': null}),
  );
  add(
    'download',
    'key-unknown-scheme',
    'an unknown scheme is unsupported-cipher',
    _descriptor({
      'contentKey': {'scheme': 'rot13', 'key': _key16, 'iv': _iv16},
    }),
  );
  add(
    'download',
    'key-scheme-case',
    'the scheme is case-sensitive',
    _descriptor({
      'contentKey': {'scheme': 'AES-128-CTR', 'key': _key16, 'iv': _iv16},
    }),
  );
  add(
    'download',
    'key-scheme-missing',
    'a missing scheme is unsupported-cipher',
    _descriptor({
      'contentKey': {'key': _key16, 'iv': _iv16},
    }),
  );
  add(
    'download',
    'key-scheme-number',
    'a non-string scheme is unsupported-cipher',
    _descriptor({
      'contentKey': {'scheme': 1, 'key': _key16},
    }),
  );
  add(
    'download',
    'key-cipher-beats-other-errors',
    'the cipher decision comes before every other check',
    {
      'files': 'x',
      'contentKey': {'scheme': 'rot13'},
    },
  );
  add(
    'download',
    'key-not-object',
    'a contentKey that is not an object is rejected',
    _descriptor({'contentKey': 'abc'}),
  );
  add(
    'download',
    'key-wrong-length',
    'a key of the wrong length is out of range',
    _descriptor({
      'contentKey': {'scheme': 'aes-128-ctr', 'key': _key32, 'iv': _iv16},
    }),
  );
  add(
    'download',
    'key-missing',
    'a missing key is rejected',
    _descriptor({
      'contentKey': {'scheme': 'aes-128-ctr', 'iv': _iv16},
    }),
  );
  add(
    'download',
    'key-not-base64',
    'a key with another alphabet is invalid-encoding',
    _descriptor({
      'contentKey': {
        'scheme': 'aes-128-ctr',
        'key': '-' * 22 + '==',
        'iv': _iv16,
      },
    }),
  );
  add(
    'download',
    'key-unpadded',
    'an unpadded key is invalid-encoding',
    _descriptor({
      'contentKey': {
        'scheme': 'aes-128-ctr',
        'key': _key16.replaceAll('=', ''),
        'iv': _iv16,
      },
    }),
  );
  add(
    'download',
    'key-trailing-bits',
    'a key with non-zero trailing bits is invalid-encoding',
    _descriptor({
      'contentKey': {
        'scheme': 'aes-128-ctr',
        'key': '${_key16.substring(0, 21)}B==',
        'iv': _iv16,
      },
    }),
  );
  add(
    'download',
    'key-whitespace',
    'a key with whitespace is invalid-encoding',
    _descriptor({
      'contentKey': {'scheme': 'aes-128-ctr', 'key': ' $_key16', 'iv': _iv16},
    }),
  );
  add(
    'download',
    'key-too-long',
    'a key text over 64 characters is too-long',
    _descriptor({
      'contentKey': {'scheme': 'aes-128-ctr', 'key': 'A' * 100, 'iv': _iv16},
    }),
  );
  add(
    'download',
    'key-number',
    'a numeric key is wrong-type',
    _descriptor({
      'contentKey': {'scheme': 'aes-128-ctr', 'key': 5, 'iv': _iv16},
    }),
  );
  add(
    'download',
    'key-iv-missing',
    'a book IV is required without perFile',
    _descriptor({
      'contentKey': {'scheme': 'aes-128-ctr', 'key': _key16},
    }),
  );
  add(
    'download',
    'key-iv-wrong-length',
    'an IV of the wrong length is out of range',
    _descriptor({
      'contentKey': {'scheme': 'aes-128-ctr', 'key': _key16, 'iv': _iv12},
    }),
  );
  add(
    'download',
    'key-perfile-ok',
    'with perFile every file carries its own IV',
    {
      'files': [
        _file({'iv': _iv16}),
        _file({'url': 'https://api.example.org/2.mp3', 'iv': _iv16}),
      ],
      'contentKey': {'scheme': 'aes-128-ctr', 'key': _key16, 'perFile': true},
    },
  );
  add(
    'download',
    'key-perfile-with-book-iv',
    'perFile with a book IV is an unexpected field',
    {
      'files': [
        _file({'iv': _iv16}),
      ],
      'contentKey': {
        'scheme': 'aes-128-ctr',
        'key': _key16,
        'iv': _iv16,
        'perFile': true,
      },
    },
  );
  add(
    'download',
    'key-perfile-missing-file-iv',
    'perFile needs an IV on every file',
    {
      'files': [_file()],
      'contentKey': {'scheme': 'aes-128-ctr', 'key': _key16, 'perFile': true},
    },
  );
  add(
    'download',
    'key-perfile-not-bool',
    'perFile must be a boolean',
    _descriptor({
      'contentKey': {
        'scheme': 'aes-128-ctr',
        'key': _key16,
        'iv': _iv16,
        'perFile': 'yes',
      },
    }),
  );
  add(
    'download',
    'file-iv-without-perfile',
    'a file IV without perFile is an unexpected field',
    {
      'files': [
        _file({'iv': _iv16}),
      ],
      'contentKey': {'scheme': 'aes-128-ctr', 'key': _key16, 'iv': _iv16},
    },
  );
  add(
    'download',
    'file-iv-on-plain',
    'a file IV on a plain descriptor is refused',
    {
      'files': [
        _file({'iv': _iv16}),
      ],
    },
  );

  // ---- progress ----
  add('progress-pull', 'valid', 'entries are typed, timestamps become UTC', [
    _entry(),
    _entry({
      'bookId': 'B002',
      'positionSeconds': 0,
      'finished': true,
      'updatedAt': '2026-12-09T10:00:00+02:00',
    }),
  ]);
  add('progress-pull', 'empty', 'an empty list is valid', <Object?>[]);
  add(
    'progress-pull',
    'not-a-list',
    'an object is rejected',
    <String, Object?>{},
  );
  add('progress-pull', 'null-result', 'null is rejected as missing', null);
  add(
    'progress-pull',
    'entry-not-object',
    'an entry that is not an object is dropped',
    ['x', _entry()],
  );
  add('progress-pull', 'missing-fields', 'every field is required', [
    {
      'positionSeconds': 1,
      'finished': true,
      'updatedAt': '2026-01-01T00:00:00Z',
    },
    {'bookId': 'a', 'finished': true, 'updatedAt': '2026-01-01T00:00:00Z'},
    {'bookId': 'b', 'positionSeconds': 1, 'updatedAt': '2026-01-01T00:00:00Z'},
    {'bookId': 'c', 'positionSeconds': 1, 'finished': true},
  ]);
  add(
    'progress-pull',
    'position-range',
    'positions outside 0..one year are dropped',
    [
      _entry({'bookId': 'a', 'positionSeconds': -1}),
      _entry({'bookId': 'b', 'positionSeconds': 31536001}),
      _entry({'bookId': 'c', 'positionSeconds': 31536000}),
    ],
  );
  add('progress-pull', 'position-string', 'a string position is dropped', [
    _entry({'positionSeconds': '5'}),
  ]);
  add('progress-pull', 'finished-string', 'a string finished is dropped', [
    _entry({'finished': 'yes'}),
  ]);
  add('progress-pull', 'duplicate-book', 'a repeated book id is dropped', [
    _entry(),
    _entry({'positionSeconds': 2}),
  ]);
  add(
    'progress-pull',
    'future',
    'a timestamp over a day ahead of the host clock is dropped',
    [
      _entry({'bookId': 'a', 'updatedAt': '2026-12-11T12:00:01Z'}),
      _entry({'bookId': 'b', 'updatedAt': '2026-12-11T12:00:00Z'}),
    ],
  );
  add(
    'progress-pull',
    'timestamp-formats',
    'timestamps without a zone or with junk are dropped',
    [
      _entry({'bookId': 'a', 'updatedAt': '2026-12-09T08:00:00'}),
      _entry({'bookId': 'b', 'updatedAt': 'yesterday'}),
      _entry({'bookId': 'c', 'updatedAt': 5}),
      _entry({'bookId': 'd', 'updatedAt': '999-12-09T08:00:00Z'}),
      _entry({'bookId': 'e', 'updatedAt': '2026-12-09T08:00:00.5Z'}),
      _entry({'bookId': 'f', 'updatedAt': '2026-12-09t08:00:00z'}),
    ],
  );
  add('progress-pull', 'bad-id', 'an invalid book id is dropped', [
    _entry({'bookId': ' x'}),
  ]);
  add(
    'progress-pull',
    'over-limit',
    'entries beyond 1000 are cut and reported',
    [
      for (var i = 0; i < 1003; i++) _entry({'bookId': 'B$i'}),
    ],
  );
  add(
    'progress-push',
    'accepted',
    'accepted up to the pushed count is valid',
    {'accepted': 2},
    {'pushedCount': 2},
  );
  add(
    'progress-push',
    'accepted-zero',
    'zero accepted is valid',
    {'accepted': 0},
    {'pushedCount': 2},
  );
  add(
    'progress-push',
    'accepted-too-many',
    'more accepted than pushed is out of range',
    {'accepted': 3},
    {'pushedCount': 2},
  );
  add(
    'progress-push',
    'accepted-missing',
    'accepted is required',
    <String, Object?>{},
    {'pushedCount': 2},
  );
  add(
    'progress-push',
    'accepted-string',
    'a string count is wrong-type',
    {'accepted': '2'},
    {'pushedCount': 2},
  );
  add(
    'progress-push',
    'accepted-negative',
    'a negative count is out of range',
    {'accepted': -1},
    {'pushedCount': 2},
  );
  add('progress-push', 'not-an-object', 'a number result is rejected', 2, {
    'pushedCount': 2,
  });

  // ---- texts ----
  add('texts', 'valid', 'a page of text items with formats', {
    'items': [
      _text(),
      _text({
        'id': 'pg84',
        'language': 'EN',
        'formats': [
          {'format': 'epub'},
          {'format': 'mobi', 'sizeBytes': 5},
          {'format': 'txt', 'label': ' Plain '},
        ],
      }),
    ],
    'nextPage': 'p2',
  });
  add('texts', 'empty', 'an empty page is valid', {'items': <Object?>[]});
  add('texts', 'not-an-object', 'a list is rejected', <Object?>[]);
  add('texts', 'missing-items', 'items is required', <String, Object?>{});
  add('texts', 'missing-title', 'a text without a title is dropped', {
    'items': [
      {
        'id': 'a',
        'authors': <Object?>[],
        'formats': [
          {'format': 'txt'},
        ],
      },
    ],
  });
  add('texts', 'formats-missing', 'formats is required', {
    'items': [
      {'id': 'a', 'title': 'T', 'authors': <Object?>[]},
    ],
  });
  add('texts', 'formats-empty', 'a text with no usable format is dropped', {
    'items': [
      _text({'formats': <Object?>[]}),
    ],
  });
  add(
    'texts',
    'formats-all-bad',
    'a text whose every format entry is bad is dropped',
    {
      'items': [
        _text({
          'formats': [
            {'format': 'pdf'},
            'epub',
          ],
        }),
      ],
    },
  );
  add(
    'texts',
    'format-unknown-dropped',
    'an unknown format is dropped, the text kept',
    {
      'items': [
        _text({
          'formats': [
            {'format': 'pdf'},
            {'format': 'epub'},
          ],
        }),
      ],
    },
  );
  add('texts', 'format-duplicate', 'a repeated format is dropped', {
    'items': [
      _text({
        'formats': [
          {'format': 'epub', 'sizeBytes': 1},
          {'format': 'epub', 'sizeBytes': 2},
        ],
      }),
    ],
  });
  add(
    'texts',
    'format-bad-size-label',
    'bad size and label of a format are dropped alone',
    {
      'items': [
        _text({
          'formats': [
            {'format': 'epub', 'sizeBytes': -1, 'label': _rep('l', 101)},
          ],
        }),
      ],
    },
  );
  add(
    'texts',
    'formats-over-sixteen',
    'format entries beyond 16 are cut and reported',
    {
      'items': [
        _text({
          'formats': [
            {'format': 'epub'},
            for (var i = 0; i < 17; i++) {'format': 'pdf'},
          ],
        }),
      ],
    },
  );
  add(
    'texts',
    'availability-refused',
    'a text that carries an availability is dropped',
    {
      'items': [
        _text({'availability': 'free'}),
      ],
    },
  );
  add('texts', 'price-refused', 'a text that carries a price is dropped', {
    'items': [
      _text({'price': 3}),
    ],
  });
  add('texts', 'language-canonical', 'a language is canonicalised', {
    'items': [
      _text({'language': 'pt-br'}),
    ],
  });
  add('texts', 'language-bad', 'a bad language is dropped alone', {
    'items': [
      _text({'language': 'portuguese'}),
    ],
  });
  add('texts', 'duplicate-id', 'a repeated id is dropped', {
    'items': [_text(), _text()],
  });
  add('texts', 'over-hundred', 'items beyond 100 are cut', {
    'items': [
      for (var i = 0; i < 102; i++) _text({'id': 't$i'}),
    ],
  });
  add('texts', 'next-page-bad', 'a bad next-page token is dropped', {
    'items': [_text()],
    'nextPage': '',
  });
  add('texts', 'format-upper-case', 'a format is case-sensitive', {
    'items': [
      _text({
        'formats': [
          {'format': 'EPUB'},
          {'format': 'txt'},
        ],
      }),
    ],
  });
  add('texts', 'size-beyond-safe-integer', 'a size beyond 2^53-1 is ignored', {
    'items': [
      _text({
        'formats': [
          {'format': 'epub', 'sizeBytes': 9007199254740992},
        ],
      }),
    ],
  });
  add('texts', 'size-zero', 'a zero size of a format is a valid size', {
    'items': [
      _text({
        'formats': [
          {'format': 'epub', 'sizeBytes': 0},
        ],
      }),
    ],
  });
  add('texts', 'authors-missing', 'a text without authors is dropped', {
    'items': [
      {
        'id': 'a',
        'title': 'T',
        'formats': [
          {'format': 'txt'},
        ],
      },
      _text({'id': 'kept'}),
    ],
  });
  add(
    'texts',
    'formats-not-a-list',
    'formats that is not a list drops the text',
    {
      'items': [
        _text({'formats': 'epub'}),
        _text({'id': 'kept'}),
      ],
    },
  );
  add('texts', 'malformed-item-among-good', 'one bad item leaves the others', {
    'items': [
      _text({'id': 'a'}),
      'not an item',
      _text({'id': 'b'}),
    ],
  });
  add(
    'text-download',
    'valid',
    'a descriptor with one file and the requested format',
    {
      'file': {
        'url': 'https://api.example.org/t/1.epub',
        'sizeBytes': 100,
        'sha256': 'A' * 64,
        'headers': {'X-A': 'b'},
      },
      'format': 'epub',
      'expiresAt': '2027-01-01T00:00:00Z',
    },
    {'requested': 'epub'},
  );
  add(
    'text-download',
    'minimal',
    'only the file URL and the format are required',
    {
      'file': {'url': 'https://api.example.org/t/1.txt'},
      'format': 'txt',
    },
  );
  add(
    'text-download',
    'format-mismatch',
    'another format than requested is rejected',
    {
      'file': {'url': 'https://api.example.org/t/1.txt'},
      'format': 'txt',
    },
    {'requested': 'epub'},
  );
  add('text-download', 'format-unknown', 'an unknown format is rejected', {
    'file': {'url': 'https://api.example.org/t/1.pdf'},
    'format': 'pdf',
  });
  add('text-download', 'format-missing', 'a missing format is rejected', {
    'file': {'url': 'https://api.example.org/t/1.txt'},
  });
  add('text-download', 'format-number', 'a numeric format is wrong-type', {
    'file': {'url': 'https://api.example.org/t/1.txt'},
    'format': 1,
  });
  add('text-download', 'content-key', 'a content key is never allowed', {
    'file': {'url': 'https://api.example.org/t/1.txt'},
    'format': 'txt',
    'contentKey': {'scheme': 'aes-128-ctr', 'key': _key16, 'iv': _iv16},
  });
  add('text-download', 'files-list', 'a files list is not the contract', {
    'files': [
      {'url': 'https://api.example.org/t/1.txt'},
    ],
    'format': 'txt',
  });
  add('text-download', 'files-two', 'two files are too many', {
    'files': [
      {'url': 'https://api.example.org/t/1.txt'},
      {'url': 'https://api.example.org/t/2.txt'},
    ],
    'format': 'txt',
  });
  add('text-download', 'file-missing', 'file is required', {'format': 'txt'});
  add('text-download', 'file-not-object', 'file must be an object', {
    'file': 'https://api.example.org/t/1.txt',
    'format': 'txt',
  });
  add(
    'text-download',
    'url-off-allowlist',
    'a URL off the allowlist is rejected',
    {
      'file': {'url': 'https://evil.example.net/t/1.txt'},
      'format': 'txt',
    },
  );
  add('text-download', 'size-over', 'a size over 100 MiB is rejected', {
    'file': {'url': 'https://api.example.org/t/1.txt', 'sizeBytes': 104857601},
    'format': 'txt',
  });
  add('text-download', 'size-max', 'a size of exactly 100 MiB is valid', {
    'file': {'url': 'https://api.example.org/t/1.txt', 'sizeBytes': 104857600},
    'format': 'txt',
  });
  add('text-download', 'size-zero', 'a zero size is rejected', {
    'file': {'url': 'https://api.example.org/t/1.txt', 'sizeBytes': 0},
    'format': 'txt',
  });
  add('text-download', 'sha-bad', 'a bad hash is rejected', {
    'file': {'url': 'https://api.example.org/t/1.txt', 'sha256': 'zz'},
    'format': 'txt',
  });
  add('text-download', 'header-forbidden', 'a forbidden header is rejected', {
    'file': {
      'url': 'https://api.example.org/t/1.txt',
      'headers': {'Host': 'x'},
    },
    'format': 'txt',
  });
  add('text-download', 'expires-bad', 'a bad expiry is rejected', {
    'file': {'url': 'https://api.example.org/t/1.txt'},
    'format': 'txt',
    'expiresAt': 'soon',
  });
  add(
    'text-download',
    'content-key-empty-object',
    'an empty content key object still rejects',
    {
      'file': {'url': 'https://api.example.org/t/1.txt'},
      'format': 'txt',
      'contentKey': <String, Object?>{},
    },
  );
  add('text-download', 'content-key-false', 'a false content key rejects', {
    'file': {'url': 'https://api.example.org/t/1.txt'},
    'format': 'txt',
    'contentKey': false,
  });
  add('text-download', 'content-key-null', 'a null content key is absent', {
    'file': {'url': 'https://api.example.org/t/1.txt'},
    'format': 'txt',
    'contentKey': null,
  });
  add('text-download', 'url-plain-http', 'a plain HTTP URL is rejected', {
    'file': {'url': 'http://api.example.org/t/1.txt'},
    'format': 'txt',
  });
  add('text-download', 'size-fraction', 'a fractional size is rejected', {
    'file': {'url': 'https://api.example.org/t/1.txt', 'sizeBytes': 1.5},
    'format': 'txt',
  });
  add('text-download', 'size-negative', 'a negative size is rejected', {
    'file': {'url': 'https://api.example.org/t/1.txt', 'sizeBytes': -5},
    'format': 'txt',
  });
  add('text-download', 'file-and-files', 'a files key beside file is refused', {
    'file': {'url': 'https://api.example.org/t/1.txt'},
    'files': [
      {'url': 'https://api.example.org/t/1.txt'},
    ],
    'format': 'txt',
  });
  add('text-download', 'null-result', 'null is rejected as missing', null);
  add('text-download', 'not-an-object', 'a list is rejected', <Object?>[]);
  return out;
}

/// The vector file as JSON data.
Map<String, Object?> contractVectors() {
  final allowlist = DomainAllowlist.parse(_defaultAllowlist);
  final cases = <Map<String, Object?>>[];
  for (final c in _cases()) {
    final options = c.options;
    final ContractContext context = ContractContext(
      allowlist: allowlist,
      now: _now,
      coverUrlsMustBeAllowlisted: options['coverUrlsMustBeAllowlisted'] == true,
      itemTagsAllowed: options['itemTagsAllowed'] == true,
    );
    final input = _expand(c.input);
    final expected = c.contract == 'sign-in'
        ? _signIn(input, context)
        : _runs[c.contract]!(input, context, options);
    cases.add({
      'name': c.name,
      'description': c.description,
      'contract': c.contract,
      'input': c.input,
      if (options.isNotEmpty) 'options': options,
      'expected': expected,
    });
  }
  return {
    'format': 1,
    'note':
        'Generated by tools/plugin-fixtures (make plugin-fixtures); do not edit by hand. '
        'The expected verdicts are what the real validators of golpo_core answer '
        '(lib/vectors_contracts.dart). Schema: vectors/README.md.',
    'limits': contractLimits,
    'context': {'now': _iso(_now), 'allowlist': _defaultAllowlist},
    'cases': cases,
  };
}
