/// Strict loader of the language-neutral fetch-safety vectors
/// (`tools/plugin-fixtures/vectors/fetch-safety.json`, task PLG-313; schema
/// in the README next to it), for `test/security/network_policy_test.dart`
/// and the plugin-host-api BDD steps.
///
/// Strict means a typo cannot skip a check: an unknown `format`, an unknown
/// or missing member, a member of the wrong type, an unknown expected shape
/// or a repeated case name throws a [FormatException] naming the place.
///
/// Outcomes are flattened the way plugin code sees them: a refusal is
/// `code/reason` (`network/domain-not-allowed`), success is `ok` or the
/// section's result (`sent`, `stripped`, `default`, a method).
library;

import 'dart:convert';
import 'dart:io';

/// The only vector format this loader understands.
const fetchSafetyFormat = 1;

/// A refused URL: must fail with [expected] before any DNS question.
typedef UrlVector = ({String name, String input, String expected});

/// Another spelling of an allowed URL: reaches exactly [host].
typedef EquivalentUrlVector = ({String name, String input, String host});

/// A DNS answer for the address URL's host, and the outcome.
typedef AddressVector = ({String name, List<String> input, String expected});

/// A `Location` answered by the redirect URL: the outcome and the one other
/// host that may be reached (null: none).
typedef RedirectVector = ({
  String name,
  String input,
  String expected,
  String? reaches,
});

/// The plugin's request at the start of a redirect chain.
typedef ChainRequest = ({
  String url,
  String? method,
  Map<String, String>? headers,
  String? body,
});

/// One scripted server URL: a redirect ([location]) or a final answer.
typedef ChainHop = ({String url, int status, String? location, String? body});

/// One request a server received, in order. [headers] maps lowercase names
/// to the value that must arrive, or null for "absent"; unnamed headers are
/// not checked. A null [body] is not checked.
typedef ChainReceived = ({
  String url,
  String method,
  String? body,
  Map<String, String?>? headers,
});

/// A redirect chain with per-hop expectations.
typedef ChainVector = ({
  String name,
  ChainRequest request,
  List<ChainHop> server,
  String expected,
  List<ChainReceived> received,
});

/// Plugin headers: refused ([expected] is `code/reason`), `stripped` or
/// `sent`, watching [header] (lowercase; null for refusals).
typedef HeaderVector = ({
  String name,
  Map<String, String> input,
  String expected,
  String? header,
});

/// A method: refused (`code/reason`) or the method the server receives.
typedef MethodVector = ({String name, String input, String expected});

/// A plugin User-Agent (null: none set): `sent` or `default`.
typedef UserAgentVector = ({String name, String? input, String expected});

/// The fixed setting every case runs in (`world` in the file).
typedef FetchSafetyWorld = ({
  List<String> urlAllowlist,
  List<String> allowlist,
  String publicAddress,
  String appVersion,
  String pluginId,
  String defaultUserAgent,
  String addressUrl,
  String redirectUrl,
  ({String url, String method, String body}) headerRequest,
  String methodUrl,
  String userAgentUrl,
});

/// The whole file.
final class FetchSafetyVectors {
  FetchSafetyVectors._({
    required this.limits,
    required this.world,
    required this.urls,
    required this.equivalentUrls,
    required this.addresses,
    required this.redirects,
    required this.chains,
    required this.headers,
    required this.methods,
    required this.userAgents,
  });

  /// Reads the committed file, looked up from the current directory upward.
  factory FetchSafetyVectors.load() => FetchSafetyVectors.parse(
    jsonDecode(File(fetchSafetyFile().path).readAsStringSync()),
  );

  /// Parses a decoded file strictly.
  factory FetchSafetyVectors.parse(Object? json) {
    final top = _Obj(json, r'$', const {
      'format',
      'note',
      'limits',
      'world',
      'urlCases',
      'equivalentUrlCases',
      'addressCases',
      'redirectCases',
      'redirectChainCases',
      'headerCases',
      'methodCases',
      'userAgentCases',
    });
    final format = top.integer('format');
    if (format != fetchSafetyFormat) {
      throw FormatException('unknown fetch-safety format $format');
    }
    top.string('note');
    final limitsObj = _Obj(top.raw('limits'), r'$.limits', _limitNames);
    final limits = {for (final k in _limitNames) k: limitsObj.integer(k)};
    final w = _Obj(top.raw('world'), r'$.world', const {
      'urlAllowlist',
      'allowlist',
      'publicAddress',
      'appVersion',
      'pluginId',
      'defaultUserAgent',
      'addressUrl',
      'redirectUrl',
      'headerRequest',
      'methodUrl',
      'userAgentUrl',
    });
    final hr = _Obj(w.raw('headerRequest'), r'$.world.headerRequest', const {
      'url',
      'method',
      'body',
    });
    final world = (
      urlAllowlist: w.strings('urlAllowlist'),
      allowlist: w.strings('allowlist'),
      publicAddress: w.string('publicAddress'),
      appVersion: w.string('appVersion'),
      pluginId: w.string('pluginId'),
      defaultUserAgent: w.string('defaultUserAgent'),
      addressUrl: w.string('addressUrl'),
      redirectUrl: w.string('redirectUrl'),
      headerRequest: (
        url: hr.string('url'),
        method: hr.string('method'),
        body: hr.string('body'),
      ),
      methodUrl: w.string('methodUrl'),
      userAgentUrl: w.string('userAgentUrl'),
    );

    return FetchSafetyVectors._(
      limits: limits,
      world: world,
      urls: _cases(top, 'urlCases', const {'url'}, (c) {
        final e = _refusal(c.raw('expected'), '${c.where}.expected');
        return (name: c.string('name'), input: c.string('url'), expected: e);
      }),
      equivalentUrls: _cases(top, 'equivalentUrlCases', const {'url'}, (c) {
        final e = _Obj(c.raw('expected'), '${c.where}.expected', const {
          'ok',
          'host',
        })..isTrue('ok');
        return (
          name: c.string('name'),
          input: c.string('url'),
          host: e.string('host'),
        );
      }),
      addresses: _cases(top, 'addressCases', const {'addresses'}, (c) {
        return (
          name: c.string('name'),
          input: c.strings('addresses'),
          expected: _outcome(c.raw('expected'), '${c.where}.expected'),
        );
      }),
      redirects: _cases(top, 'redirectCases', const {'location', 'reaches'}, (
        c,
      ) {
        return (
          name: c.string('name'),
          input: c.string('location'),
          expected: _outcome(c.raw('expected'), '${c.where}.expected'),
          reaches: c.nullableString('reaches'),
        );
      }),
      chains: _cases(top, 'redirectChainCases', const {
        'request',
        'server',
        'received',
      }, _chain),
      headers: _cases(top, 'headerCases', const {'headers'}, (c) {
        final input = c.stringMap('headers');
        final raw = c.raw('expected');
        if (raw is Map && raw['ok'] == false) {
          return (
            name: c.string('name'),
            input: input,
            expected: _refusal(raw, '${c.where}.expected'),
            header: null,
          );
        }
        final e = _Obj(raw, '${c.where}.expected', const {
          'ok',
          'header',
          'received',
        })..isTrue('ok');
        return (
          name: c.string('name'),
          input: input,
          expected: e.oneOf('received', const {'sent', 'stripped'}),
          header: e.string('header'),
        );
      }),
      methods: _cases(top, 'methodCases', const {'method'}, (c) {
        final raw = c.raw('expected');
        final String expected;
        if (raw is Map && raw['ok'] == false) {
          expected = _refusal(raw, '${c.where}.expected');
        } else {
          final e = _Obj(raw, '${c.where}.expected', const {'ok', 'received'})
            ..isTrue('ok');
          expected = e.string('received');
        }
        return (
          name: c.string('name'),
          input: c.string('method'),
          expected: expected,
        );
      }),
      userAgents: _cases(top, 'userAgentCases', const {'userAgent'}, (c) {
        final e = _Obj(c.raw('expected'), '${c.where}.expected', const {
          'ok',
          'received',
        })..isTrue('ok');
        return (
          name: c.string('name'),
          input: c.nullableString('userAgent'),
          expected: e.oneOf('received', const {'sent', 'default'}),
        );
      }),
    );
  }

  /// `limits`: equal to the host's policy constants.
  final Map<String, int> limits;
  final FetchSafetyWorld world;
  final List<UrlVector> urls;
  final List<EquivalentUrlVector> equivalentUrls;
  final List<AddressVector> addresses;
  final List<RedirectVector> redirects;
  final List<ChainVector> chains;
  final List<HeaderVector> headers;
  final List<MethodVector> methods;
  final List<UserAgentVector> userAgents;

  /// Case counts by section name in the file.
  Map<String, int> get counts => {
    'urlCases': urls.length,
    'equivalentUrlCases': equivalentUrls.length,
    'addressCases': addresses.length,
    'redirectCases': redirects.length,
    'redirectChainCases': chains.length,
    'headerCases': headers.length,
    'methodCases': methods.length,
    'userAgentCases': userAgents.length,
  };

  /// The address case named [name].
  AddressVector address(String name) =>
      addresses.singleWhere((v) => v.name == name);

  /// The User-Agent case named [name].
  UserAgentVector userAgent(String name) =>
      userAgents.singleWhere((v) => v.name == name);
}

/// `tools/plugin-fixtures/vectors/fetch-safety.json`, found from the
/// current directory upward.
File fetchSafetyFile() {
  var dir = Directory.current.absolute;
  while (true) {
    final candidate = File(
      '${dir.path}/tools/plugin-fixtures/vectors/fetch-safety.json',
    );
    if (candidate.existsSync()) return candidate;
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('tools/plugin-fixtures/vectors/fetch-safety.json');
    }
    dir = parent;
  }
}

const _limitNames = {
  'fetchMaxRedirects',
  'fetchMaxResolvedAddresses',
  'fetchMaxRequestHeaders',
  'fetchMaxRequestHeaderBytes',
  'fetchMaxUrlLength',
  'fetchMaxUserAgentChars',
};

/// A JSON object whose members must be exactly [members].
final class _Obj {
  _Obj(Object? value, this.where, Set<String> members) {
    if (value is! Map<String, Object?>) {
      throw FormatException('$where is not an object');
    }
    map = value;
    final unknown = map.keys.toSet().difference(members);
    if (unknown.isNotEmpty) {
      throw FormatException('$where has unknown members $unknown');
    }
    final missing = members.difference(map.keys.toSet());
    if (missing.isNotEmpty) {
      throw FormatException('$where lacks members $missing');
    }
  }

  late final Map<String, Object?> map;
  final String where;

  Object? raw(String key) => map[key];

  T _typed<T>(String key) {
    final v = map[key];
    if (v is! T) throw FormatException('$where.$key is not a $T');
    return v;
  }

  String string(String key) => _typed<String>(key);
  String? nullableString(String key) => _typed<String?>(key);
  int integer(String key) => _typed<int>(key);

  List<String> strings(String key) {
    final list = _typed<List<Object?>>(key);
    if (list.any((e) => e is! String)) {
      throw FormatException('$where.$key is not a list of strings');
    }
    return list.cast<String>();
  }

  Map<String, String> stringMap(String key) {
    final m = _typed<Map<String, Object?>>(key);
    if (m.values.any((e) => e is! String)) {
      throw FormatException('$where.$key has a value that is not a string');
    }
    return m.cast<String, String>();
  }

  void isTrue(String key) {
    if (map[key] != true) throw FormatException('$where.$key is not true');
  }

  String oneOf(String key, Set<String> values) {
    final v = string(key);
    if (!values.contains(v)) {
      throw FormatException('$where.$key: "$v" is not one of $values');
    }
    return v;
  }
}

/// The cases of [section]: every case has `name`, `description`,
/// `expected` and [members].
List<T> _cases<T>(
  _Obj top,
  String section,
  Set<String> members,
  T Function(_Obj c) read,
) {
  final list = top._typed<List<Object?>>(section);
  final names = <String>{};
  return [
    for (final (i, raw) in list.indexed)
      () {
        final c = _Obj(raw, '\$.$section[$i]', {
          'name',
          'description',
          'expected',
          ...members,
        });
        if (!names.add(c.string('name'))) {
          throw FormatException(
            '${c.where}: repeated name ${c.string('name')}',
          );
        }
        c.string('description');
        return read(c);
      }(),
  ];
}

/// `{ok: false, code, reason}` as `code/reason`.
String _refusal(Object? raw, String where) {
  final e = _Obj(raw, where, const {'ok', 'code', 'reason'});
  if (e.raw('ok') != false) throw FormatException('$where.ok is not false');
  return '${e.string('code')}/${e.string('reason')}';
}

/// `{ok: true}` as `ok`, or a refusal.
String _outcome(Object? raw, String where) {
  if (raw is Map && raw['ok'] == false) return _refusal(raw, where);
  _Obj(raw, where, const {'ok'}).isTrue('ok');
  return 'ok';
}

ChainVector _chain(_Obj c) {
  final r = _Obj(c.raw('request'), '${c.where}.request', {
    'url',
    ...?(c.raw('request') as Map?)?.keys
        .where((k) => const {'method', 'headers', 'body'}.contains(k))
        .cast<String>(),
  });
  final server = c._typed<List<Object?>>('server');
  final received = c._typed<List<Object?>>('received');
  return (
    name: c.string('name'),
    request: (
      url: r.string('url'),
      method: r.map.containsKey('method') ? r.string('method') : null,
      headers: r.map.containsKey('headers') ? r.stringMap('headers') : null,
      body: r.map.containsKey('body') ? r.string('body') : null,
    ),
    server: [
      for (final (i, raw) in server.indexed)
        () {
          final where = '${c.where}.server[$i]';
          final isRedirect = raw is Map && raw.containsKey('location');
          final h = _Obj(
            raw,
            where,
            isRedirect
                ? const {'url', 'status', 'location'}
                : const {'url', 'status', 'body'},
          );
          return (
            url: h.string('url'),
            status: h.integer('status'),
            location: isRedirect ? h.string('location') : null,
            body: isRedirect ? null : h.string('body'),
          );
        }(),
    ],
    expected: _outcome(c.raw('expected'), '${c.where}.expected'),
    received: [
      for (final (i, raw) in received.indexed)
        () {
          final optional = raw is Map
              ? raw.keys.where((k) => k == 'body' || k == 'headers')
              : const <Object?>[];
          final g = _Obj(raw, '${c.where}.received[$i]', {
            'url',
            'method',
            ...optional.cast<String>(),
          });
          Map<String, String?>? headers;
          if (g.map.containsKey('headers')) {
            final m = g._typed<Map<String, Object?>>('headers');
            if (m.values.any((v) => v != null && v is! String)) {
              throw FormatException('${g.where}.headers: not string or null');
            }
            headers = m.cast<String, String?>();
          }
          return (
            url: g.string('url'),
            method: g.string('method'),
            body: g.map.containsKey('body') ? g.string('body') : null,
            headers: headers,
          );
        }(),
    ],
  );
}
