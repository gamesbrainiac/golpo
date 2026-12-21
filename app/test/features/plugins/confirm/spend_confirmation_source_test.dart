// "No other constructor of SpendConfirmation exists" (task 4.6 acceptance;
// design D8), checked on the source of every library the app ships: the
// app's `lib/` and every package's `lib/`. Dart already keeps the private
// constructor to its own library and a `final` class from being extended or
// implemented elsewhere; these checks pin what Dart cannot: that the
// library has exactly one constructor, calls it only from the issuer's two
// mints, and that each mint has exactly one caller: the confirmation
// gateway acquire port, which mints only from the core controller's
// redeemed approval (design D6 of add-search-and-downloads, SRD-206). The
// old `issueAfterUserConfirmed` mint has no caller any more (SRD-210): the
// host sheet over the core approval is the one way a spend is confirmed.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _library =
    '../packages/golpo_plugin_host/lib/src/gateway/'
    'spend_confirmation.dart';
const _acquirePort =
    '../packages/golpo_plugin_host/lib/src/gateway/'
    'gateway_acquire_port.dart';

/// Every Dart file under the app's and the packages' `lib/`.
Map<String, String> _shippedSources() {
  final roots = <Directory>[
    Directory('lib'),
    for (final p in Directory('../packages').listSync().whereType<Directory>())
      Directory('${p.path}/lib'),
  ];
  final out = <String, String>{};
  for (final root in roots.where((d) => d.existsSync())) {
    for (final f in root.listSync(recursive: true).whereType<File>()) {
      if (f.path.endsWith('.dart')) {
        out[f.path.replaceAll(r'\', '/')] = f.readAsStringSync();
      }
    }
  }
  return out;
}

/// The text between the braces of the declaration starting at [start].
String _body(String source, int start) {
  final open = source.indexOf('{', start);
  var depth = 0;
  for (var i = open; i < source.length; i++) {
    if (source[i] == '{') depth++;
    if (source[i] == '}' && --depth == 0) {
      return source.substring(open + 1, i);
    }
  }
  throw StateError('unbalanced braces');
}

/// [source] without `//` comments (doc comments included), so prose cannot
/// match a code pattern.
String _code(String source) =>
    source.replaceAll(RegExp(r'//.*$', multiLine: true), '');

Map<String, int> _counts(Map<String, String> sources, RegExp pattern) => {
  for (final MapEntry(:key, :value) in sources.entries)
    if (pattern.allMatches(value).isNotEmpty)
      key: pattern.allMatches(value).length,
};

/// Any reference to the private constructor: a call or a tear-off.
final _privateConstructor = RegExp(r'\bSpendConfirmation\s*\.\s*_\b');

/// Any reference to the mint: a call or a tear-off.
final _mint = RegExp(r'\bissueAfterUserConfirmed\b');

/// Any reference to the mint from a redeemed core approval.
final _approvalMint = RegExp(r'\bissueForRedeemedApproval\b');

/// Any reference to the redemption.
final _redeem = RegExp(r'\bredeemForAcquire\b');

/// A subtype or extension of the class.
final _subtype = RegExp(
  r'\b(extends|implements|with|on)\b[^{;()]*\bSpendConfirmation\b(?![\w$])',
);

/// An extension type over the class.
final _extensionType = RegExp(r'extension\s+type[^{;]*\bSpendConfirmation\b');

void main() {
  late Map<String, String> sources;
  late Map<String, String> code;
  late String library;

  setUpAll(() {
    sources = _shippedSources();
    code = {
      for (final MapEntry(:key, :value) in sources.entries) key: _code(value),
    };
    library = sources[_library] ?? (throw StateError('missing $_library'));
  });

  test('the patterns catch what they look for', () {
    for (final bad in [
      'final c = SpendConfirmation._(issuer, token);',
      'final make = SpendConfirmation . _;',
    ]) {
      expect(_privateConstructor.hasMatch(bad), isTrue, reason: bad);
    }
    expect(_mint.hasMatch('final f = issuer.issueAfterUserConfirmed;'), isTrue);
    expect(
      _redeem.hasMatch('c.redeemForAcquire(pluginId: p, bookId: b)'),
      isTrue,
    );
    for (final bad in [
      'class Fake implements SpendConfirmation {',
      'final class Fake extends SpendConfirmation {',
      'class Fake with A, SpendConfirmation {',
      'class Fake implements Object, SpendConfirmation {',
      'extension Spend on SpendConfirmation {',
    ]) {
      expect(_subtype.hasMatch(bad), isTrue, reason: bad);
    }
    expect(
      _extensionType.hasMatch(
        'extension type Fake(SpendConfirmation c) implements Object {',
      ),
      isTrue,
    );
    for (final fine in [
      'class SpendConfirmationIssuer {',
      'Future<void> f(SpendConfirmation c) {',
      'final class A extends B { SpendConfirmation? c; }',
    ]) {
      expect(_subtype.hasMatch(fine), isFalse, reason: fine);
    }
    expect(
      _code('a; // SpendConfirmation._(\n/// SpendConfirmation._'),
      'a; \n',
    );
  });

  test('the class is final and has exactly one, private, non-const '
      'constructor', () {
    final declarations = RegExp(
      r'^(.*)\bclass\s+SpendConfirmation\b',
      multiLine: true,
    ).allMatches(library).toList();
    expect(declarations, hasLength(1));
    expect(declarations.single.group(1)!.trim(), 'final');

    final body = _body(library, declarations.single.start);
    final constructors = RegExp(
      r'^\s*(const\s+|factory\s+|external\s+)*SpendConfirmation\s*(\.\s*[\w$]+)?\s*\(',
      multiLine: true,
    ).allMatches(body).toList();
    expect(constructors.map((m) => m.group(0)!.trim()), [
      'SpendConfirmation._(',
    ]);
    for (final banned in [
      'factory',
      'const SpendConfirmation',
      'copyWith',
      'fromJson',
      'toJson',
      'static ',
    ]) {
      expect(body, isNot(contains(banned)), reason: banned);
    }
  });

  test('the private constructor is called only by the issuer mints', () {
    // The declaration and one call in each mint.
    expect(_counts(code, _privateConstructor), {_library: 3});
    final libraryCode = code[_library]!;
    for (final signature in [
      'SpendConfirmation issueAfterUserConfirmed(',
      'SpendConfirmation? issueForRedeemedApproval(ApprovalRedeemed approval)',
    ]) {
      final mint = libraryCode.indexOf(signature);
      expect(mint, isNonNegative, reason: signature);
      final mintBody = _body(libraryCode, mint);
      expect(
        _privateConstructor.allMatches(mintBody),
        hasLength(1),
        reason: signature,
      );
    }
    // The approval mint claims the approval before anything else.
    final approvalMint = _body(
      libraryCode,
      libraryCode.indexOf('issueForRedeemedApproval(ApprovalRedeemed'),
    );
    expect(
      approvalMint.trimLeft(),
      startsWith('if (!approval.claim()) return null;'),
    );
  });

  test('nothing extends, implements, mixes in or wraps SpendConfirmation', () {
    expect(_counts(code, _subtype), isEmpty);
    expect(_counts(code, _extensionType), isEmpty);
  });

  test('nothing calls the old mint: no second way to confirm a spend', () {
    // Only its definition remains; the app has no caller at all.
    expect(_counts(code, _mint), {_library: 1});
    expect(
      code.keys
          .where((k) => k.startsWith('lib/'))
          .where((k) => _mint.hasMatch(code[k]!)),
      isEmpty,
    );
  });

  test('only the gateway acquire port mints from a redeemed approval', () {
    // The definition and the port's one call.
    expect(_counts(code, _approvalMint), {_library: 1, _acquirePort: 1});
  });

  test('the token never leaves the library except to the gateway', () {
    // The token is a private field; the only way out is a SpendRedeemed,
    // which only PluginGateway.acquire asks for.
    expect(library, contains('final String _token;'));
    expect(_counts(code, _redeem), {
      _library: 1,
      '../packages/golpo_plugin_host/lib/src/gateway/plugin_gateway.dart': 1,
    });
  });
}
