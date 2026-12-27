// `SpendConfirmation` and `PluginGateway.acquire` (task 4.6 of
// add-plugin-runtime; spec "Host-confirmed acquisition"; design D8), over the
// real scheduler and real QuickJS plugins. The plugin records every
// `acquire` call it receives (id, method, token, argument count) and hands
// the record back through `search`, so each test sees exactly what reached
// the plugin.
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

late Directory _dir;
late PluginScheduler _scheduler;
late GatewayPluginTable _table;
late PluginGateway _gateway;
late SpendConfirmationIssuer _issuer;
late DateTime _clock;
var _n = 0;

const _capabilities = {PluginCapability.search, PluginCapability.account};

const _bundle = r'''
var calls = [];
async function search(q) {
  return { items: calls.map(function (c, i) {
    return { id: 'c' + i, title: JSON.stringify(c), authors: ['A'], availability: 'free' };
  }) };
}
async function getDetails(id) { return null; }
async function signIn() {}
async function signOut() {}
async function getAccount() { return { signedIn: true, creditBalance: 3 }; }
async function acquire(id, method, options) {
  calls.push({ id: id, method: method, token: options && options.confirmationToken,
    keys: Object.keys(options || {}), count: arguments.length });
  switch (id) {
    case 'pending': return { status: 'pending' };
    case 'bad': return { status: 'bought', creditsSpent: 0 };
    case 'net': throw host.PluginError('network', 'store down', { reason: 'offline' });
  }
  return { status: 'owned' };
}
''';

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

Future<String> _install({
  Set<PluginCapability> capabilities = _capabilities,
  bool enabled = true,
}) async {
  final id = 'test.acquire.p${_n++}';
  final file = File('${_dir.path}/$id.js')..writeAsStringSync(_bundle);
  await _scheduler.register(
    PluginBundle(
      pluginId: id,
      capabilities: capabilities,
      bundlePath: file.path,
      sha256: _sha(file.readAsBytesSync()),
      networkDomains: const ['example.org'],
    ),
  );
  _table.put(
    GatewayPlugin(
      pluginId: id,
      capabilities: capabilities,
      allowlist: DomainAllowlist.parse(const ['example.org']),
      enabled: enabled,
    ),
  );
  return id;
}

/// The `acquire` calls plugin [id] received, in order.
Future<List<Map<String, Object?>>> _received(String id) async {
  final page = await _gateway.search(id, const PluginSearchQuery(text: 'x'));
  return [
    for (final item in page.valueOrNull!.items)
      jsonDecode(item.title) as Map<String, Object?>,
  ];
}

PluginBookDetails _details(
  String bookId, {
  PluginAvailability availability = const CreditAvailability(1),
  List<AcquireMethod> methods = const [AcquireMethod.credit],
}) => PluginBookDetails(
  item: PluginBookItem(
    id: bookId,
    title: 'Dracula',
    authors: const ['Bram Stoker'],
    availability: availability,
  ),
  acquireMethods: methods,
);

/// What the app's controller does after the user's tap.
SpendConfirmation _confirm(String pluginId, String bookId, {int credits = 1}) =>
    _issuer.issueAfterUserConfirmed(
      SpendOffer.fromDetails(
        pluginId,
        _details(bookId, availability: CreditAvailability(credits)),
        pluginGeneration: _scheduler.generationOf(pluginId).number,
      )!,
    );

GatewayError _error<T>(GatewayResult<T> r) {
  expect(r, isA<GatewayFailure<T>>(), reason: '$r');
  return r.errorOrNull!;
}

void main() {
  setUpAll(() async {
    _dir = Directory.systemTemp.createTempSync('golpo-acquire-test');
    _table = GatewayPluginTable();
    _scheduler = PluginScheduler(signInFlavour: SignInFlavour.open);
    _gateway = PluginGateway(scheduler: _scheduler, plugins: _table);
  });

  setUp(() {
    _clock = DateTime.utc(2026, 12, 10, 12);
    _issuer = SpendConfirmationIssuer(now: () => _clock);
  });

  tearDownAll(() async {
    await _scheduler.dispose();
    _dir.deleteSync(recursive: true);
  });

  group('SpendOffer', () {
    test('takes the plugin, id, title and exact cost from the details', () {
      final offer = SpendOffer.fromDetails(
        'p',
        _details('B001', availability: const CreditAvailability(3)),
        pluginGeneration: 1,
      )!;
      expect(offer.pluginId, 'p');
      expect(offer.bookId, 'B001');
      expect(offer.title, 'Dracula');
      expect(offer.credits, 3);
    });

    test('there is no offer for owned or free titles, or without credit', () {
      expect(
        SpendOffer.fromDetails(
          'p',
          _details('B', availability: const OwnedAvailability()),
          pluginGeneration: 1,
        ),
        isNull,
      );
      expect(
        SpendOffer.fromDetails(
          'p',
          _details('B', availability: const FreeAvailability()),
          pluginGeneration: 1,
        ),
        isNull,
      );
      expect(
        SpendOffer.fromDetails(
          'p',
          _details('B', methods: const [AcquireMethod.free]),
          pluginGeneration: 1,
        ),
        isNull,
      );
      expect(
        SpendOffer.fromDetails(
          'p',
          _details('B', methods: []),
          pluginGeneration: 1,
        ),
        isNull,
      );
      for (final credits in [0, -1, ContractLimits.maxCredits + 1]) {
        expect(
          SpendOffer.fromDetails(
            'p',
            _details('B', availability: CreditAvailability(credits)),
            pluginGeneration: 1,
          ),
          isNull,
          reason: '$credits',
        );
      }
    });
  });

  group('SpendConfirmation', () {
    test('binds the offer, the credit method and a 60 second expiry', () {
      final c = _confirm('p', 'B001', credits: 2);
      expect(c.pluginId, 'p');
      expect(c.bookId, 'B001');
      expect(c.title, 'Dracula');
      expect(c.credits, 2);
      expect(c.method, AcquireMethod.credit);
      expect(c.issuedAt, _clock);
      expect(c.expiresAt, _clock.add(const Duration(seconds: 60)));
      expect(c.isSpent, isFalse);
    });

    test('tokens are 128 random bits in base64url, never repeated', () {
      final tokens = <String>{};
      for (var i = 0; i < 2000; i++) {
        final r = _confirm(
          'p',
          'B',
        ).redeemForAcquire(pluginId: 'p', bookId: 'B');
        final token = (r as SpendRedeemed).token;
        expect(token, matches(RegExp(r'^[A-Za-z0-9_-]{22}$')));
        expect(base64Url.decode('$token=='), hasLength(16));
        tokens.add(token);
      }
      expect(tokens, hasLength(2000));
    });

    test('the first redemption consumes it, whatever its answer', () {
      final c = _confirm('p', 'B');
      expect(
        c.redeemForAcquire(pluginId: 'q', bookId: 'B'),
        isA<SpendRefused>(),
      );
      expect(c.isSpent, isTrue);
      final again = c.redeemForAcquire(pluginId: 'p', bookId: 'B');
      expect((again as SpendRefused).refusal, SpendRefusal.spent);
    });

    test('refuses another plugin or book, and outside its lifetime', () {
      SpendRefusal refusal(SpendRedemption r) => (r as SpendRefused).refusal;
      expect(
        refusal(
          _confirm('p', 'B').redeemForAcquire(pluginId: 'q', bookId: 'B'),
        ),
        SpendRefusal.otherPlugin,
      );
      expect(
        refusal(
          _confirm('p', 'B').redeemForAcquire(pluginId: 'p', bookId: 'C'),
        ),
        SpendRefusal.otherBook,
      );
      final late = _confirm('p', 'B');
      _clock = _clock.add(const Duration(seconds: 60));
      expect(
        refusal(late.redeemForAcquire(pluginId: 'p', bookId: 'B')),
        SpendRefusal.expired,
      );
      final justInTime = _confirm('p', 'B');
      _clock = _clock.add(const Duration(seconds: 59, milliseconds: 999));
      expect(
        justInTime.redeemForAcquire(pluginId: 'p', bookId: 'B'),
        isA<SpendRedeemed>(),
      );
      final backwards = _confirm('p', 'B');
      _clock = _clock.subtract(const Duration(seconds: 1));
      expect(
        refusal(backwards.redeemForAcquire(pluginId: 'p', bookId: 'B')),
        SpendRefusal.expired,
      );
    });

    test('its text never shows the token', () {
      final c = _confirm('p', 'B');
      final description = c.toString();
      final token = (c.redeemForAcquire(
        pluginId: 'p',
        bookId: 'B',
      ) as SpendRedeemed).token;
      expect(description, isNot(contains(token)));
      expect(c.toString(), isNot(contains(token)));
      expect(c.toString(), contains('spent'));
    });
  });

  group('PluginGateway.acquire', () {
    test('calls acquire(id, "credit", { confirmationToken }) once', () async {
      final id = await _install();
      final c = _confirm(id, 'B001');
      final result = await _gateway.acquire(id, 'B001', 'credit', c);
      expect(
        result.valueOrNull,
        const PluginAcquireResult(AcquireStatus.owned),
      );
      expect(c.isSpent, isTrue);
      final calls = await _received(id);
      expect(calls, hasLength(1));
      final call = calls.single;
      expect(call['id'], 'B001');
      expect(call['method'], 'credit');
      expect(call['keys'], ['confirmationToken']);
      expect(call['count'], 3);
      expect(call['token'], matches(RegExp(r'^[A-Za-z0-9_-]{22}$')));
    });

    test('pending is a result too', () async {
      final id = await _install();
      final result = await _gateway.acquire(
        id,
        'pending',
        'credit',
        _confirm(id, 'pending'),
      );
      expect(
        result.valueOrNull,
        const PluginAcquireResult(AcquireStatus.pending),
      );
    });

    test(
      'concurrent calls with one confirmation reach the plugin once',
      () async {
        final id = await _install();
        final c = _confirm(id, 'B001');
        final results = await Future.wait([
          for (var i = 0; i < 5; i++) _gateway.acquire(id, 'B001', 'credit', c),
        ]);
        expect(results.where((r) => r.isSuccess), hasLength(1));
        for (final r in results.where((r) => !r.isSuccess)) {
          final error = _error(r);
          expect(error.code, GatewayErrorCode.confirmationRefused);
          expect(error.reason, 'spent');
        }
        expect(await _received(id), hasLength(1));
      },
    );

    test('a failed call spends the confirmation; a retry needs a new one '
        'and sends a new token', () async {
      final id = await _install();
      final first = _confirm(id, 'net');
      final failed = _error(await _gateway.acquire(id, 'net', 'credit', first));
      expect(failed.code, GatewayErrorCode.network);
      final reused = _error(await _gateway.acquire(id, 'net', 'credit', first));
      expect(reused.code, GatewayErrorCode.confirmationRefused);
      expect(reused.reason, 'spent');
      final second = _confirm(id, 'net');
      _error(await _gateway.acquire(id, 'net', 'credit', second));
      final calls = await _received(id);
      expect(calls, hasLength(2));
      expect(calls[0]['token'], isNot(calls[1]['token']));
    });

    test('a non-credit method is a plugin-fault without a call', () async {
      final id = await _install();
      for (final method in ['purchase', 'free', 'Credit', '']) {
        final c = _confirm(id, 'B001');
        final error = _error(await _gateway.acquire(id, 'B001', method, c));
        expect(error.code, GatewayErrorCode.pluginFault, reason: method);
        expect(error.reason, 'invalid-method');
        expect(error.pluginSuspended, isFalse);
        expect(c.isSpent, isTrue);
      }
      expect(await _received(id), isEmpty);
      expect(_scheduler.suspensionOf(id), isNull);
    });

    test('a confirmation for another plugin, book or time is refused '
        'without a call', () async {
      final id = await _install();
      final other = await _install();
      Future<GatewayError> attempt(SpendConfirmation c, String book) async =>
          _error(await _gateway.acquire(id, book, 'credit', c));

      final forOther = await attempt(_confirm(other, 'B001'), 'B001');
      expect(forOther.code, GatewayErrorCode.confirmationRefused);
      expect(forOther.reason, 'other-plugin');
      final otherBook = await attempt(_confirm(id, 'B002'), 'B001');
      expect(otherBook.reason, 'other-book');
      final stale = _confirm(id, 'B001');
      _clock = _clock.add(spendConfirmationLifetime);
      final expired = await attempt(stale, 'B001');
      expect(expired.reason, 'expired');
      expect(await _received(id), isEmpty);
      expect(await _received(other), isEmpty);
    });

    test('the usual gate applies after the confirmation is consumed', () async {
      final disabled = await _install(enabled: false);
      final c = _confirm(disabled, 'B001');
      expect(
        _error(await _gateway.acquire(disabled, 'B001', 'credit', c)).code,
        GatewayErrorCode.disabled,
      );
      expect(c.isSpent, isTrue);

      final searchOnly = await _install(
        capabilities: const {PluginCapability.search},
      );
      final error = _error(
        await _gateway.acquire(
          searchOnly,
          'B001',
          'credit',
          _confirm(searchOnly, 'B001'),
        ),
      );
      expect(error.code, GatewayErrorCode.unsupported);
      expect(error.reason, 'capability-missing');
    });

    test('a result outside the contract is a counted plugin-fault', () async {
      final id = await _install();
      final error = _error(
        await _gateway.acquire(id, 'bad', 'credit', _confirm(id, 'bad')),
      );
      expect(error.code, GatewayErrorCode.pluginFault);
      expect(error.reason, 'invalid-output');
      expect(await _received(id), hasLength(1));
    });
  });
}
