/// TEST ONLY: the mock audiobook store the conformance fixture plugin
/// (`test/fixtures/conformance/plugin.js`) talks to, as routes on the
/// hermetic TLS harness (`https_harness.dart`), so the plugin's `host.fetch`
/// calls are real HTTPS requests through the real secure client.
///
/// The store keeps real state: a signed-in session (bearer token from a
/// sign-in code), a credit balance, owned titles, acquisitions that are
/// idempotent by `Idempotency-Key`, and latest-wins progress. Tests read the
/// state to assert what the plugin did at the store, and script failures
/// with [limitNext], [failNext] and [revokeSessions].
///
/// Routes (all on `api.example.org`, JSON): see the header of `plugin.js`.
library;

import 'dart:convert';
import 'dart:io';

import 'https_harness.dart';

/// The host of the store's API.
const mockStoreApiHost = 'api.example.org';

/// The sign-in code the store's login page "redirects" with.
const mockStoreSignInCode = 'code-abc';

/// The content key of keyed titles (AES-128-CTR: 16 byte key and IV).
final mockStoreKey = List<int>.generate(16, (i) => 0x40 + i);
final mockStoreIv = List<int>.generate(16, (i) => 0x80 + i);

/// The value of the `x-download-token` header the store asks the host to send
/// when downloading a keyed title: a secret the host must never log.
const mockStoreDownloadSecret = 'dl-secret-7f3a9c41-b05d';

/// One title of the catalogue.
final class MockBook {
  const MockBook(
    this.id,
    this.title,
    this.author, {
    this.narrator = 'Alan Smith',
    this.credits = 1,
    this.keyed = false,
    this.series,
    this.seriesPosition,
  });

  final String id;
  final String title;
  final String author;
  final String narrator;

  /// 0 is free.
  final int credits;

  /// Whether the download carries a content key.
  final bool keyed;
  final String? series;
  final int? seriesPosition;

  int get durationSeconds => 36000 + int.parse(id.substring(1)) * 60;
  int get sizeBytes => 3 * (1000000 + 1);
}

/// A companion text.
final class MockText {
  const MockText(this.id, this.title, this.author, this.formats);

  final String id;
  final String title;
  final String author;

  /// Format name to size.
  final Map<String, int> formats;
}

/// The catalogue: five named titles and 25 `Mock Tale` fillers (so a search
/// for "mock" has three pages of ten).
final mockCatalog = <MockBook>[
  const MockBook('B001', 'Dracula', 'Bram Stoker', keyed: true),
  const MockBook('B002', 'Dracula Dramatized', 'Bram Stoker', credits: 2),
  const MockBook('B003', 'Frankenstein', 'Mary Shelley'),
  const MockBook('B004', 'The Time Machine', 'H. G. Wells', credits: 0),
  const MockBook(
    'B005',
    'Persuasion',
    'Jane Austen',
    series: 'Austen Collection',
    seriesPosition: 5,
  ),
  for (var i = 6; i <= 30; i++)
    MockBook(
      'B${i.toString().padLeft(3, '0')}',
      'Mock Tale ${i - 5}',
      'Mock Author',
    ),
];

const mockTexts = <MockText>[
  MockText('pg345', 'Dracula', 'Bram Stoker', {'epub': 600000, 'txt': 800000}),
  MockText('pg84', 'Frankenstein', 'Mary Shelley', {'epub': 450000}),
  MockText('pg1342', 'Pride and Prejudice', 'Jane Austen', {
    'epub': 700000,
    'mobi': 720000,
    'txt': 730000,
  }),
];

/// The mock store, mounted on [harness].
final class MockStore {
  MockStore(this.harness) {
    _mount();
  }

  final HttpsHarness harness;

  /// Credits the signed-in account has.
  int credits = 3;

  /// Ids of the titles the account owns.
  final owned = <String>{'B003'};

  /// Valid session tokens.
  final tokens = <String>{};

  /// Every token ever revoked (by sign-out or [revokeSessions]).
  final revoked = <String>[];

  /// Sign-in codes that were exchanged.
  final exchangedCodes = <String>[];

  /// Every acquire request that reached the store: book and idempotency key.
  final acquireRequests = <({String bookId, String key})>[];

  /// Charges made: book and credits (an idempotent repeat adds none).
  final charges = <({String bookId, int credits})>[];

  /// Idempotency key to the book it acquired.
  final _acquired = <String, String>{};

  /// Progress by plugin book id.
  final progress = <String, ({double position, bool finished, DateTime at})>{};

  /// Fields replacing those of a title's `/books/<id>` answer (a hostile or
  /// broken store: an off-allowlist sample, a negative size).
  final detailOverrides = <String, Map<String, Object?>>{};

  /// Ids a `/search` answer reports as owned although the account does not
  /// own them (a plugin or store claiming an acquisition nobody made).
  final searchClaimsOwned = <String>{};

  /// The query parameters of the latest `/search` request.
  Map<String, String> lastSearchQuery = const {};

  /// Credits each acquisition charges on top of the title's price (a store
  /// or plugin that charges more than the user was shown).
  int overcharge = 0;

  /// When set, `/account` reports this balance instead of the real one (a
  /// lying plugin or store).
  int? reportedCredits;

  /// When true, the next acquisition makes the following `/account` request
  /// answer 500 (the balance read right after an acquire fails).
  bool failAccountAfterNextAcquire = false;

  /// Refunds made: book and credits.
  final refunds = <({String bookId, int credits})>[];

  /// Spends [n] credits without any acquisition through the host (the
  /// plugin calling a purchase endpoint itself, or the user buying on the
  /// store's website).
  void spendOutOfBand(int n) => credits -= n;

  /// Refunds every charge of [bookId].
  void refund(String bookId) {
    for (final c in charges.where((c) => c.bookId == bookId)) {
      credits += c.credits;
      refunds.add(c);
    }
    owned.remove(bookId);
  }

  final _limits = <String, int>{};
  final _failures = <String, int>{};
  var _tokenCounter = 0;

  /// The next request to [path] answers 429 with `Retry-After: [seconds]`.
  void limitNext(String path, int seconds) => _limits[path] = seconds;

  /// The next request to [path] answers [status] with an empty body.
  void failNext(String path, int status) => _failures[path] = status;

  /// Ends every session at the store (the next authenticated call is 401).
  void revokeSessions() {
    revoked.addAll(tokens);
    tokens.clear();
  }

  /// A progress entry written by another device.
  void writeProgress(
    String bookId,
    double position,
    DateTime at, {
    bool finished = false,
  }) => progress[bookId] = (position: position, finished: finished, at: at);

  // -------------------------------------------------------------------------

  static String _b64(List<int> bytes) => base64.encode(bytes);

  String? _bearer(HttpRequest r) {
    final h = r.headers.value('authorization');
    if (h == null || !h.startsWith('Bearer ')) return null;
    final t = h.substring(7);
    return tokens.contains(t) ? t : null;
  }

  bool _signedIn(HttpRequest r) => _bearer(r) != null;

  Map<String, Object?> _bookJson(MockBook b, {required bool signedIn}) => {
    'id': b.id,
    'title': b.title,
    'authors': [b.author],
    'narrators': [b.narrator],
    'durationSeconds': b.durationSeconds,
    'cover': 'https://cdn.example.org/covers/${b.id}.jpg',
    'credits': b.credits,
    'owned': signedIn && owned.contains(b.id),
    'description': '${b.title}, read aloud.',
    'publisher': 'Mock Audio',
    'releaseDate': '2020-05-17',
    'language': 'en',
    if (b.series != null)
      'series': {'name': b.series, 'position': b.seriesPosition},
    'chapters': [
      for (var i = 1; i <= 3; i++)
        {'title': 'Part $i', 'seconds': b.durationSeconds ~/ 3},
    ],
    'sampleUrl': 'https://cdn.example.org/samples/${b.id}.mp3',
    'sizeBytes': b.sizeBytes,
  };

  /// Answers [status] with a JSON [body] and optional [headers].
  Future<void> _reply(
    HttpRequest r,
    int status,
    Object? body, {
    Map<String, String> headers = const {},
  }) {
    r.response
      ..statusCode = status
      ..headers.contentType = ContentType.json;
    headers.forEach(r.response.headers.set);
    if (body != null) r.response.write(jsonEncode(body));
    return r.response.close();
  }

  /// A scripted failure for [path], or null.
  Future<void>? _scripted(HttpRequest r, String path) {
    final wait = _limits.remove(path);
    if (wait != null) {
      return _reply(
        r,
        429,
        {'error': 'rate-limited'},
        headers: {'retry-after': '$wait'},
      );
    }
    final status = _failures.remove(path);
    if (status != null) return _reply(r, status, null);
    return null;
  }

  /// The request body of the request being handled. Must be called before
  /// the handler first awaits: the harness records the request just before
  /// it calls the handler.
  Map<String, Object?> _body() {
    final bytes = harness.requests.last.body;
    if (bytes.isEmpty) return const {};
    return jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
  }

  void _route(
    String path,
    Future<void> Function(HttpRequest r, Map<String, Object?> body) handler,
  ) {
    harness.on('https://$mockStoreApiHost/v1$path', (r) {
      final body = _body();
      return _scripted(r, '/v1$path') ?? handler(r, body);
    });
  }

  void _mount() {
    _route('/token', (r, body) {
      if (body['code'] != mockStoreSignInCode) {
        return _reply(r, 400, {'error': 'invalid-code'});
      }
      exchangedCodes.add(body['code']! as String);
      final token = 'tok-${++_tokenCounter}-${DateTime.now().microsecond}x9';
      tokens.add(token);
      return _reply(r, 200, {'accessToken': token});
    });
    _route('/session/revoke', (r, _) {
      final t = _bearer(r);
      if (t == null) return _reply(r, 401, {'error': 'unauthorized'});
      tokens.remove(t);
      revoked.add(t);
      return _reply(r, 204, null);
    });
    _route('/account', (r, _) {
      if (!_signedIn(r)) return _reply(r, 401, {'error': 'unauthorized'});
      return _reply(r, 200, {
        'name': 'Ann Reader',
        'credits': reportedCredits ?? credits,
        'owned': owned.length,
      });
    });
    _route('/search', (r, _) {
      final q = lastSearchQuery = r.uri.queryParameters;
      final text = (q['q'] ?? '').toLowerCase();
      final author = q['author']?.toLowerCase();
      final narrator = q['narrator']?.toLowerCase();
      final size = int.parse(q['size'] ?? '10');
      final page = int.parse((q['page'] ?? 'p1').substring(1));
      final hits = [
        for (final b in mockCatalog)
          if (b.title.toLowerCase().contains(text) &&
              (author == null || b.author.toLowerCase().contains(author)) &&
              (narrator == null || b.narrator.toLowerCase().contains(narrator)))
            b,
      ];
      final from = (page - 1) * size;
      final slice = hits.skip(from).take(size).toList();
      final signedIn = _signedIn(r);
      return _reply(r, 200, {
        'items': [
          for (final b in slice)
            {
              ..._bookJson(b, signedIn: signedIn),
              if (searchClaimsOwned.contains(b.id)) 'owned': true,
            },
        ],
        if (from + size < hits.length) 'next': 'p${page + 1}',
      });
    });
    for (final book in mockCatalog) {
      _route('/books/${book.id}', (r, _) {
        return _reply(r, 200, {
          ..._bookJson(book, signedIn: _signedIn(r)),
          ...?detailOverrides[book.id],
        });
      });
      _route('/books/${book.id}/acquire', (r, _) {
        if (!_signedIn(r)) return _reply(r, 401, {'error': 'unauthorized'});
        final key = r.headers.value('idempotency-key');
        if (key == null || key.isEmpty) {
          return _reply(r, 400, {'error': 'idempotency-key-required'});
        }
        acquireRequests.add((bookId: book.id, key: key));
        if (failAccountAfterNextAcquire) {
          failAccountAfterNextAcquire = false;
          failNext('/v1/account', 500);
        }
        if (_acquired[key] == book.id || owned.contains(book.id)) {
          return _reply(r, 200, {'status': 'owned'});
        }
        final cost = book.credits + overcharge;
        if (credits < cost) {
          return _reply(r, 402, {'error': 'insufficient-credits'});
        }
        credits -= cost;
        owned.add(book.id);
        _acquired[key] = book.id;
        charges.add((bookId: book.id, credits: cost));
        return _reply(r, 200, {'status': 'owned'});
      });
      _route('/books/${book.id}/download', (r, _) {
        if (!_signedIn(r)) return _reply(r, 401, {'error': 'unauthorized'});
        if (!owned.contains(book.id)) {
          return _reply(r, 403, {'error': 'not-owned'});
        }
        return _reply(r, 200, {
          'files': [
            for (var i = 1; i <= 3; i++)
              {
                'url': 'https://cdn.example.org/audio/${book.id}/part$i.mp3',
                'size': 1000000 + 1,
                'mime': 'audio/mpeg',
                'sha256': '${i % 10}' * 64,
                if (book.keyed)
                  'headers': {'x-download-token': mockStoreDownloadSecret},
              },
          ],
          'chapters': [
            for (var i = 1; i <= 3; i++)
              {'title': 'Part $i', 'seconds': book.durationSeconds ~/ 3},
          ],
          if (book.keyed)
            'key': {
              'scheme': 'aes-128-ctr',
              'key': _b64(mockStoreKey),
              'iv': _b64(mockStoreIv),
            },
          'expiresAt': DateTime.now()
              .toUtc()
              .add(const Duration(hours: 1))
              .toIso8601String(),
        });
      });
    }
    _route('/metadata', (r, _) {
      final q = r.uri.queryParameters;
      final title = (q['title'] ?? '').toLowerCase();
      final author = q['author']?.toLowerCase();
      final matches = <(double, MockBook)>[];
      for (final b in mockCatalog) {
        final t = b.title.toLowerCase();
        var score = 0.0;
        if (t == title) {
          score = 0.9;
        } else if (t.contains(title) || title.contains(t)) {
          score = 0.6;
        }
        if (score == 0) continue;
        if (author != null && b.author.toLowerCase().contains(author)) {
          score += 0.05;
        }
        matches.add((score, b));
      }
      matches.sort((a, b) => b.$1.compareTo(a.$1));
      return _reply(r, 200, {
        'matches': [
          for (final (score, b) in matches.take(10))
            {..._bookJson(b, signedIn: false), 'score': score},
        ],
      });
    });
    _route('/progress', (r, body) {
      if (!_signedIn(r)) return _reply(r, 401, {'error': 'unauthorized'});
      if (r.method == 'PUT') {
        final entries = (body['entries']! as List<Object?>)
            .cast<Map<String, Object?>>();
        for (final e in entries) {
          final id = e['bookId']! as String;
          final at = DateTime.parse(e['updatedAt']! as String).toUtc();
          final old = progress[id];
          if (old == null || at.isAfter(old.at)) {
            progress[id] = (
              position: (e['position']! as num).toDouble(),
              finished: e['finished']! as bool,
              at: at,
            );
          }
        }
        return _reply(r, 200, {'accepted': entries.length});
      }
      final since = r.uri.queryParameters['since'];
      final after = since == null ? null : DateTime.parse(since).toUtc();
      return _reply(r, 200, {
        'entries': [
          for (final e in progress.entries)
            if (after == null || e.value.at.isAfter(after))
              {
                'bookId': e.key,
                'position': e.value.position,
                'finished': e.value.finished,
                'updatedAt': e.value.at.toIso8601String(),
              },
        ],
      });
    });
    _route('/texts', (r, _) {
      final q = r.uri.queryParameters;
      final text = (q['q'] ?? '').toLowerCase();
      final page = int.parse((q['page'] ?? 'p1').substring(1));
      const size = 2;
      final hits = [
        for (final t in mockTexts)
          if (t.title.toLowerCase().contains(text)) t,
      ];
      final from = (page - 1) * size;
      return _reply(r, 200, {
        'items': [
          for (final t in hits.skip(from).take(size))
            {
              'id': t.id,
              'title': t.title,
              'authors': [t.author],
              'language': 'en',
              'formats': [
                for (final f in t.formats.entries)
                  {
                    'format': f.key,
                    'size': f.value,
                    'label': f.key.toUpperCase(),
                  },
              ],
            },
        ],
        if (from + size < hits.length) 'next': 'p${page + 1}',
      });
    });
    for (final text in mockTexts) {
      _route('/texts/${text.id}/download', (r, _) {
        final format = r.uri.queryParameters['format'];
        final size = text.formats[format];
        if (size == null) return _reply(r, 404, {'error': 'not-found'});
        return _reply(r, 200, {
          'url': 'https://cdn.example.org/texts/${text.id}.$format',
          'size': size,
          'expiresAt': DateTime.now()
              .toUtc()
              .add(const Duration(hours: 1))
              .toIso8601String(),
        });
      });
    }
  }
}
