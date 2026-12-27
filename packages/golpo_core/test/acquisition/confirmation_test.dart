// The host confirmation step of the acquisition controller (task SRD-205;
// book-acquisition spec: "Host-owned confirmation before spending",
// "Confirmation cannot be skipped", "Single-use confirmation token").
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

const _title = PluginTitle(
  pluginId: 'test.account.credit',
  pluginName: 'Mock Store',
  sourceId: 'd1',
);
const _header = AcquisitionHeader(title: 'Dracula', authors: ['Bram Stoker']);

AcquisitionDetails _credits(Object? n, {bool price = false}) =>
    AcquisitionDetails(
      title: 'Dracula',
      methods: const ['credit'],
      credits: n,
      hasPrice: price,
    );

const _s = Duration(seconds: 1);

/// Names that would suggest a way around the confirmation.
final _suspicious = RegExp(
  r'skip|bypass|auto_?confirm|one_?tap|inline|remember|silent|'
  r'pre_?approv|force|no_?confirm|without_?confirm|unattended',
  caseSensitive: false,
);

/// One controller over fakes whose answers a test changes as time passes.
final class _World {
  _World({
    Set<String>? library,
    bool libraryFails = false,
    AcquisitionAuditStore? audit,
  }) : clock = FakeClock(DateTime.utc(2026, 3, 5, 12)) {
    connectivity = FakeConnectivity();
    details = FakeDetailsPort((_, _) async {
      final error = detailsError;
      if (error != null) throw error;
      return detailsNow;
    });
    account = FakeAccountPort((_, _) async {
      final error = accountError;
      if (error != null) throw error;
      return AccountSnapshot(account: accountNow, updatedAt: clock.now());
    });
    this.library = _ScriptedLibrary(library ?? {}, fails: libraryFails);
    store =
        audit ??
        InMemoryAcquisitionAuditStore(
          redact: (pluginId, text) {
            redactorCalls.add((pluginId, text));
            return text.replaceAll('sk-SECRET', '[redacted]');
          },
          newId: () => 'attempt-${++_ids}',
          clock: clock.now,
        );
    controller = build();
  }

  final FakeClock clock;
  late final FakeConnectivity connectivity;
  late final FakeDetailsPort details;
  late final FakeAccountPort account;
  late final _ScriptedLibrary library;
  late final AcquisitionAuditStore store;
  late final AcquisitionController controller;
  final generations = FakePluginGenerations();
  final redactorCalls = <(String, String)>[];
  final tokens = <String>[];
  var _ids = 0;
  var _tokenCount = 0;

  AcquisitionDetails detailsNow = _credits(1);
  AcquisitionAccount accountNow = const AcquisitionAccount.signedIn(balance: 3);
  Object? detailsError;
  Object? accountError;

  AcquisitionController build({PluginTitle title = _title}) {
    final c = AcquisitionController(
      generations: generations,
      title: title,
      header: _header,
      details: details,
      account: account,
      library: library,
      connectivity: connectivity,
      clock: clock,
      audit: store,
      acquirer: FakeAcquirePort.answering(
        const AcquireAccepted(pending: false),
        generations: generations,
      ),
      entitlement: FakeEntitlementPort.answering(const EntitlementVerified()),
      pending: PendingAcquisitions(
        entitlement: FakeEntitlementPort.answering(const EntitlementVerified()),
        connectivity: connectivity,
        clock: clock,
        audit: store,
      ),
      signIn: FakeSignInPort(),
      newToken: () {
        final t = 'token-${++_tokenCount}';
        tokens.add(t);
        return t;
      },
    );
    addTearDown(c.dispose);
    return c;
  }

  /// Loads and taps the primary action.
  Future<ActionGate> open() async {
    await controller.load();
    return controller.tapPrimaryAction();
  }

  AcquisitionConfirming get confirming =>
      controller.state as AcquisitionConfirming;

  AcquisitionReady get ready => controller.state as AcquisitionReady;

  Future<List<AcquisitionAttempt>> rows() => store.list();
}

final class _ScriptedLibrary implements LibraryLookup {
  _ScriptedLibrary(this.ids, {required this.fails});
  final Set<String> ids;
  bool fails;
  int calls = 0;

  @override
  Future<bool> contains(PluginTitle title) async {
    calls++;
    if (fails) throw StateError('library database is locked');
    return ids.contains(title.sourceId);
  }
}

/// An audit store that cannot write.
final class _ThrowingStore extends AcquisitionAuditStore {
  @override
  Future<AcquisitionAttempt> start({
    required String pluginId,
    required String pluginName,
    required String sourceId,
    required String title,
    required int creditCost,
    String method = 'credit',
  }) => Future.error(StateError('disk full'));

  @override
  Future<AcquisitionAttempt> resolve(
    String attemptId,
    AcquisitionOutcome outcome, {
    String? errorCode,
    String? errorMessage,
    String? libraryBookId,
  }) => Future.error(StateError('disk full'));

  @override
  Future<AcquisitionAttempt?> find(String attemptId) async => null;

  @override
  Future<List<AcquisitionAttempt>> list({
    String? pluginId,
    String? sourceId,
  }) async => const [];

  @override
  Future<AcquisitionClearCount> clearResolved() => throw StateError('boom');
}

/// `lib/acquisition` of golpo_core, wherever the test runs from.
final String _acquisitionDir = File.fromUri(
  Isolate.resolvePackageUriSync(
    Uri.parse('package:golpo_core/acquisition/acquisition_controller.dart'),
  )!,
).parent.path;

/// The controller's source without `//` comments.
String _controllerCode() =>
    File('$_acquisitionDir/acquisition_controller.dart')
        .readAsStringSync()
        .replaceAll(RegExp(r'//.*'), '');

/// The text between the braces of the block starting at or after [start].
String _block(String source, int start) {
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

/// The body of the class [name] in [source].
String _classBody(String source, String name) {
  final at = RegExp('\\bclass\\s+$name\\b').firstMatch(source);
  if (at == null) throw StateError('no class $name');
  return _block(source, at.start);
}

/// Each member declared directly in a class [body] (brace depth 0), by name,
/// with its declaration text up to the name.
Map<String, String> _members(String body) {
  final out = <String, String>{};
  var depth = 0;
  var parens = 0;
  final current = StringBuffer();
  void flush() {
    final text = current.toString().trim();
    current.clear();
    if (text.isEmpty) return;
    final head = text.split(RegExp(r'[(=;{]')).first.trim();
    final name = RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*$').firstMatch(head)?[0];
    if (name != null) out[name] = text;
  }

  for (var i = 0; i < body.length; i++) {
    final c = body[i];
    if (c == '{') depth++;
    if (c == '}') {
      depth--;
      if (depth == 0 && parens == 0) {
        flush();
        continue;
      }
    }
    if (depth == 0) {
      if (c == '(') parens++;
      if (c == ')') parens--;
      if (c == ';' && parens == 0) {
        current.write(c);
        flush();
        continue;
      }
      current.write(c);
    }
  }
  return out;
}

/// The parameter names of the controller's constructor.
Set<String> _constructorParameters(String code) {
  final body = _classBody(code, 'AcquisitionController');
  final start = body.indexOf('AcquisitionController({');
  final end = body.indexOf('})', start);
  final list = body.substring(start + 'AcquisitionController({'.length, end);
  return {
    for (final p in list.split(','))
      if (p.trim().isNotEmpty)
        RegExp(r'([A-Za-z_$][A-Za-z0-9_$]*)\s*(=.*)?$')
            .firstMatch(p.trim())![1]!,
  };
}

ApprovalRedemption _redeem(
  AcquisitionController c,
  SpendApproval a, {
  String? pluginId,
  String? sourceId,
  int? credits,
}) => c.redeemApproval(
  a,
  pluginId: pluginId ?? a.pluginId,
  sourceId: sourceId ?? a.sourceId,
  credits: credits ?? a.credits,
);

void main() {
  group('which taps open the confirmation', () {
    test('"Use 1 credit" shows the host sheet with host-built data', () async {
      final w = _World();
      expect(await w.open(), ActionGate.confirm);
      final sheet = w.confirming.sheet;
      expect(sheet.title, 'Dracula');
      expect(sheet.pluginName, 'Mock Store');
      expect(sheet.credits, 1);
      expect(sheet.balanceBefore, 3);
      expect(sheet.balanceAfter, 2);
      expect(sheet.costChanged, isFalse);
      expect(sheet.notice, isNull);
      expect(sheet.question, 'Use 1 credit for Dracula from Mock Store?');
      expect(sheet.confirmLabel, 'Confirm, use 1 credit');
      expect(sheet.cancelLabel, 'Cancel, do not use 1 credit');
      expect(
        sheet.balanceText,
        'Your balance: 3 credits. After this: 2 credits.',
      );
      expect(w.controller.state.name, 'confirming');
      expect(
        await w.rows(),
        isEmpty,
        reason: 'showing the sheet records nothing',
      );
    });

    test(
      'the plugin name comes from the manifest and no price is shown',
      () async {
        final w = _World()..detailsNow = _credits(2, price: true);
        await w.open();
        final sheet = w.confirming.sheet;
        expect(sheet.pluginName, _title.pluginName);
        final money = RegExp(
          r'[\$€£¥]|\d\.\d\d|price|USD|EUR',
          caseSensitive: false,
        );
        for (final text in sheet.texts) {
          expect(money.hasMatch(text), isFalse, reason: text);
        }
      },
    );

    test(
      'the title falls back to the search header when details have none',
      () async {
        final w = _World()
          ..detailsNow = const AcquisitionDetails(
            methods: ['credit'],
            credits: 1,
          );
        await w.open();
        expect(w.confirming.sheet.title, 'Dracula');
      },
    );

    final noSheet =
        <
          String,
          (AcquisitionDetails, AcquisitionAccount, Set<String>, ActionGate)
        >{
          'free download': (
            const AcquisitionDetails(methods: ['free']),
            const AcquisitionAccount.signedIn(balance: 3),
            <String>{},
            ActionGate.proceed,
          ),
          'owned download': (
            _credits(1),
            const AcquisitionAccount.signedIn(balance: 3, ownsTitle: true),
            <String>{},
            ActionGate.proceed,
          ),
          'sign in': (
            _credits(1),
            const AcquisitionAccount.signedOut(),
            <String>{},
            ActionGate.proceed,
          ),
          'play': (
            _credits(1),
            const AcquisitionAccount.signedIn(balance: 3),
            {'d1'},
            ActionGate.play,
          ),
          'not enough credits': (
            _credits(4),
            const AcquisitionAccount.signedIn(balance: 3),
            <String>{},
            ActionGate.unavailable,
          ),
          'balance unknown': (
            _credits(1),
            const AcquisitionAccount.signedIn(),
            <String>{},
            ActionGate.unavailable,
          ),
          'invalid cost': (
            _credits(0),
            const AcquisitionAccount.signedIn(balance: 3),
            <String>{},
            ActionGate.unavailable,
          ),
          'no account': (
            _credits(1),
            const AcquisitionAccount.none(),
            <String>{},
            ActionGate.unavailable,
          ),
        };
    for (final MapEntry(:key, :value) in noSheet.entries) {
      test('$key: no spend confirmation, nothing recorded', () async {
        final (details, account, library, gate) = value;
        final w = _World(library: library)
          ..detailsNow = details
          ..accountNow = account;
        expect(await w.open(), gate);
        expect(w.controller.state, isA<AcquisitionReady>());
        expect(await w.controller.confirm(), isNull);
        expect(await w.rows(), isEmpty);
      });
    }

    test(
      'a second tap while the sheet is open or being prepared does nothing',
      () async {
        final w = _World();
        await w.controller.load();
        w.clock.advance(_s * 61);
        final gate = Completer<AcquisitionDetails>();
        w.details.handler = (_, _) => gate.future;
        final first = w.controller.tapPrimaryAction();
        expect(w.controller.state, isA<AcquisitionCheckingCost>());
        expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
        gate.complete(_credits(1));
        expect(await first, ActionGate.confirm);
        expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
        expect(w.details.calls, 2);
      },
    );
  });

  group('stale details are refreshed (60 s on the injected clock)', () {
    test('59 s: the shown details are used, no new call', () async {
      final w = _World();
      await w.controller.load();
      w.clock.advance(_s * 59);
      expect(await w.controller.tapPrimaryAction(), ActionGate.confirm);
      expect(w.details.calls, 1);
      expect(w.account.calls, 1);
    });

    test(
      '60 s: details and balance are fetched again before the sheet',
      () async {
        final w = _World();
        await w.controller.load();
        w.clock.advance(_s * 60);
        final seen = <String>[];
        w.controller.changes.listen((s) => seen.add(s.name));
        expect(await w.controller.tapPrimaryAction(), ActionGate.confirm);
        expect(w.details.calls, 2);
        expect(w.account.calls, 2);
        await pumpEventQueue();
        expect(seen, ['checking', 'confirming']);
        expect(w.confirming.sheet.credits, 1);
        expect(w.confirming.sheet.costChanged, isFalse);
      },
    );

    test('only what is stale is fetched', () async {
      final w = _World();
      await w.controller.load();
      w.clock.advance(_s * 40);
      await w.controller.refreshAccount();
      w.clock.advance(_s * 21);
      await w.controller.tapPrimaryAction();
      expect(w.details.calls, 2, reason: 'details are 61 s old');
      expect(w.account.calls, 2, reason: 'the balance is 21 s old');
    });

    test('a fresh balance on the refresh is what the sheet shows', () async {
      final w = _World();
      await w.controller.load();
      w.accountNow = const AcquisitionAccount.signedIn(balance: 5);
      w.clock.advance(_s * 61);
      await w.controller.tapPrimaryAction();
      expect(w.confirming.sheet.balanceBefore, 5);
      expect(w.confirming.sheet.balanceAfter, 4);
    });

    test('details failing to refresh: no sheet with the old cost', () async {
      final w = _World();
      await w.controller.load();
      w
        ..detailsError = const AcquisitionCallError('network')
        ..clock.advance(_s * 61);
      expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
      expect(w.ready.message, AcquisitionStrings.network);
      expect(await w.controller.confirm(), isNull);
      expect(await w.rows(), isEmpty);
      // The next tap tries the refresh again.
      w.detailsError = null;
      expect(await w.controller.tapPrimaryAction(), ActionGate.confirm);
      expect(w.details.calls, 3);
    });

    test('the title disappeared: not-found, no action', () async {
      final w = _World();
      await w.controller.load();
      w
        ..detailsError = const AcquisitionCallError(
          'not-entitled',
          reason: 'not-found',
        )
        ..clock.advance(_s * 61);
      expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
      expect(w.controller.state, isA<AcquisitionNotFound>());
    });

    test('the balance cannot be refreshed: unknown, no spend', () async {
      final w = _World();
      await w.controller.load();
      w
        ..accountError = const AcquisitionCallError('network')
        ..clock.advance(_s * 61);
      expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
      expect(w.ready.decision.action, isA<BalanceUnknownAction>());
      expect(w.ready.canRetry, isTrue);
    });

    test('signed out meanwhile: "Sign in", no sheet', () async {
      final w = _World();
      await w.controller.load();
      w
        ..accountError = const AcquisitionCallError('auth-required')
        ..clock.advance(_s * 61);
      expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
      expect(w.ready.decision.action, isA<SignInAction>());
    });

    test(
      'a sheet left open past 60 s is refreshed and confirmed again',
      () async {
        final w = _World();
        await w.open();
        w.detailsNow = _credits(2);
        w.clock.advance(_s * 61);
        expect(await w.controller.confirm(), isNull);
        expect(w.details.calls, 2);
        expect(w.confirming.sheet.credits, 2);
        expect(w.confirming.sheet.notice, 'Cost changed');
        expect(await w.rows(), isEmpty);
        final approval = await w.controller.confirm();
        expect(approval, isNotNull);
        expect(approval!.credits, 2);
      },
    );
  });

  group('cost changed', () {
    test(
      'a higher cost the balance covers: new cost, notice, fresh confirm',
      () async {
        final w = _World();
        await w.controller.load();
        expect(w.ready.decision.action.label, 'Use 1 credit');
        w
          ..detailsNow = _credits(2)
          ..clock.advance(_s * 61);
        expect(await w.controller.tapPrimaryAction(), ActionGate.confirm);
        final sheet = w.confirming.sheet;
        expect(sheet.credits, 2);
        expect(sheet.previousCredits, 1);
        expect(sheet.notice, 'Cost changed');
        expect(w.confirming.message, 'Cost changed');
        expect(sheet.question, 'Use 2 credits for Dracula from Mock Store?');
        expect(sheet.confirmLabel, 'Confirm, use 2 credits');
        expect(await w.rows(), isEmpty);
        final approval = await w.controller.confirm();
        expect(approval!.credits, 2);
        expect((await w.rows()).single.creditCost, 2);
      },
    );

    test('a lower cost is also announced', () async {
      final w = _World()..detailsNow = _credits(2);
      await w.controller.load();
      w
        ..detailsNow = _credits(1)
        ..clock.advance(_s * 61);
      await w.controller.tapPrimaryAction();
      expect(w.confirming.sheet.notice, 'Cost changed');
    });

    final noConfirm = <String, void Function(_World)>{
      'cost above the balance': (w) => w.detailsNow = _credits(4),
      'balance dropped to 0': (w) =>
          w.accountNow = const AcquisitionAccount.signedIn(balance: 0),
      'cost became invalid': (w) => w.detailsNow = _credits(0),
      'credit method withdrawn': (w) =>
          w.detailsNow = const AcquisitionDetails(methods: ['purchase']),
    };
    for (final MapEntry(:key, :value) in noConfirm.entries) {
      test('$key: no confirm is possible, the matching state shows', () async {
        final w = _World();
        await w.controller.load();
        value(w);
        w.clock.advance(_s * 61);
        expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
        expect(w.ready.decision.action.spends, isFalse);
        expect(w.ready.decision.action.isButton, isFalse);
        expect(await w.controller.confirm(), isNull);
        expect(await w.rows(), isEmpty);
      });
    }

    test(
      'the account now owns the title: Download is offered, no sheet',
      () async {
        final w = _World();
        await w.controller.load();
        w
          ..accountNow = const AcquisitionAccount.signedIn(
            balance: 3,
            ownsTitle: true,
          )
          ..clock.advance(_s * 61);
        expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
        expect(w.ready.decision.action, isA<DownloadOwnedAction>());
      },
    );
  });

  group('cancel', () {
    test(
      'spends nothing and records "cancelled" through the redactor',
      () async {
        final w = _World();
        await w.open();
        await w.controller.cancelConfirmation();
        expect(w.controller.state, isA<AcquisitionReady>());
        expect(w.ready.decision.action, isA<UseCreditsAction>());
        final row = (await w.rows()).single;
        expect(row.outcome, AcquisitionOutcome.cancelled);
        expect(row.title, 'Dracula');
        expect(row.pluginName, 'Mock Store');
        expect(row.pluginId, _title.pluginId);
        expect(row.sourceId, 'd1');
        expect(row.creditCost, 1);
        expect(row.confirmationKind, 'sheet');
        expect(row.finishedAt, isNotNull);
        expect(w.redactorCalls, contains((_title.pluginId, 'Dracula')));
        expect(w.tokens, isEmpty, reason: 'no token is minted for a cancel');
      },
    );

    test(
      'secrets in plugin text are redacted in the cancelled record',
      () async {
        final w = _World()
          ..detailsNow = const AcquisitionDetails(
            title: 'Dracula sk-SECRET',
            methods: ['credit'],
            credits: 1,
          );
        await w.open();
        await w.controller.cancelConfirmation();
        expect((await w.rows()).single.title, 'Dracula [redacted]');
      },
    );

    test('the recorded cost is the one the sheet showed', () async {
      final w = _World();
      await w.controller.load();
      w
        ..detailsNow = _credits(2)
        ..clock.advance(_s * 61);
      await w.controller.tapPrimaryAction();
      await w.controller.cancelConfirmation();
      expect((await w.rows()).single.creditCost, 2);
    });

    test('cancel twice or outside the sheet records one row', () async {
      final w = _World();
      await w.controller.load();
      await w.controller.cancelConfirmation();
      expect(await w.rows(), isEmpty);
      await w.controller.tapPrimaryAction();
      await Future.wait([
        w.controller.cancelConfirmation(),
        w.controller.cancelConfirmation(),
      ]);
      expect(await w.rows(), hasLength(1));
    });

    test('after a cancel the next tap shows the sheet again', () async {
      final w = _World();
      await w.open();
      await w.controller.cancelConfirmation();
      expect(await w.controller.tapPrimaryAction(), ActionGate.confirm);
      expect(w.details.calls, 1, reason: 'details are still fresh');
      expect(await w.controller.confirm(), isNotNull);
      expect([for (final r in await w.rows()) r.outcome.name]..sort(), [
        'cancelled',
        'pending',
      ]);
    });

    test(
      'leaving the screen with the sheet open records "cancelled"',
      () async {
        final w = _World();
        await w.open();
        w.controller.dispose();
        await pumpEventQueue();
        expect((await w.rows()).single.outcome, AcquisitionOutcome.cancelled);
      },
    );

    test('cancel while the cost is being checked: no sheet, no row', () async {
      final w = _World();
      await w.controller.load();
      w.clock.advance(_s * 61);
      final gate = Completer<AcquisitionDetails>();
      w.details.handler = (_, _) => gate.future;
      final tap = w.controller.tapPrimaryAction();
      await w.controller.cancelConfirmation();
      expect(w.controller.state, isA<AcquisitionReady>());
      gate.complete(_credits(1));
      expect(await tap, ActionGate.unavailable);
      expect(w.controller.state, isA<AcquisitionReady>());
      expect(await w.rows(), isEmpty);
    });
  });

  group('confirm and the single-use approval', () {
    test(
      'binds plugin, source, cost and time; records one pending attempt',
      () async {
        final w = _World();
        await w.open();
        final approval = await w.controller.confirm();
        expect(approval, isNotNull);
        approval!;
        expect(approval.pluginId, _title.pluginId);
        expect(approval.sourceId, 'd1');
        expect(approval.credits, 1);
        expect(approval.issuedAt, w.clock.now());
        expect(approval.expiresAt, w.clock.now().add(spendApprovalLifetime));
        expect(approval.isUsed, isFalse);
        expect(w.controller.state, isA<AcquisitionConfirmed>());
        final row = (await w.rows()).single;
        expect(row.outcome, AcquisitionOutcome.pending);
        expect(row.id, approval.attemptId);
        expect(approval.toString(), isNot(contains('token-1')));
        expect(row.toString(), isNot(contains('token-1')));
      },
    );

    test(
      'redeemed once for its own acquisition; a second time it is spent',
      () async {
        final w = _World();
        await w.open();
        final approval = (await w.controller.confirm())!;
        final first = _redeem(w.controller, approval);
        expect(first, isA<ApprovalRedeemed>());
        expect((first as ApprovalRedeemed).token, 'token-1');
        expect(first.attemptId, approval.attemptId);
        expect(first.toString(), isNot(contains('token-1')));
        expect(approval.isUsed, isTrue);
        final second = _redeem(w.controller, approval);
        expect((second as ApprovalRefused).refusal, ApprovalRefusal.spent);
        expect((await w.rows()).single.outcome, AcquisitionOutcome.pending);
      },
    );

    test('double tap on Confirm: one approval, one row, one token', () async {
      final w = _World();
      await w.open();
      final results = await Future.wait([
        w.controller.confirm(),
        w.controller.confirm(),
      ]);
      expect(results.whereType<SpendApproval>(), hasLength(1));
      expect(await w.rows(), hasLength(1));
      expect(w.tokens, hasLength(1));
      expect(await w.controller.confirm(), isNull);
    });

    test('confirm after the approval was consumed does nothing', () async {
      final w = _World();
      await w.open();
      final approval = (await w.controller.confirm())!;
      _redeem(w.controller, approval);
      expect(await w.controller.confirm(), isNull);
      expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
      expect(await w.rows(), hasLength(1));
    });

    test('expires after the lifetime', () async {
      final w = _World();
      await w.open();
      final ok = (await w.controller.confirm())!;
      w.clock.advance(spendApprovalLifetime - _s);
      expect(_redeem(w.controller, ok), isA<ApprovalRedeemed>());

      final w2 = _World();
      await w2.open();
      final late = (await w2.controller.confirm())!;
      w2.clock.advance(spendApprovalLifetime);
      final r = _redeem(w2.controller, late);
      expect((r as ApprovalRefused).refusal, ApprovalRefusal.expired);
      // Nothing was sent: the attempt ends failed, a new confirmation is needed.
      await pumpEventQueue();
      final row = (await w2.rows()).single;
      expect(row.outcome, AcquisitionOutcome.failed);
      expect(row.errorCode, 'confirmation-expired');
      expect(w2.controller.state, isA<AcquisitionReady>());
      expect(await w2.controller.tapPrimaryAction(), ActionGate.confirm);
    });

    final mismatches = <String, (ApprovalRefusal, String?, String?, int?)>{
      'other plugin': (ApprovalRefusal.otherPlugin, 'other.plugin', null, null),
      'other title': (ApprovalRefusal.otherTitle, null, 'c1', null),
      'other cost': (ApprovalRefusal.costChanged, null, null, 2),
    };
    for (final MapEntry(:key, :value) in mismatches.entries) {
      test('$key: refused, never yields the token, approval void', () async {
        final (refusal, plugin, source, credits) = value;
        final w = _World();
        await w.open();
        final approval = (await w.controller.confirm())!;
        final r = _redeem(
          w.controller,
          approval,
          pluginId: plugin,
          sourceId: source,
          credits: credits,
        );
        expect((r as ApprovalRefused).refusal, refusal);
        expect(r.toString(), isNot(contains('token-1')));
        expect(_redeem(w.controller, approval), isA<ApprovalRefused>());
      });
    }

    test('an approval from another controller is refused', () async {
      final w = _World();
      await w.open();
      final approval = (await w.controller.confirm())!;
      final other = w.build();
      await other.load();
      final r = _redeem(other, approval);
      expect((r as ApprovalRefused).refusal, ApprovalRefusal.foreign);
    });

    test(
      'after dispose the approval is refused and its attempt cancelled',
      () async {
        final w = _World();
        await w.open();
        final approval = (await w.controller.confirm())!;
        w.controller.dispose();
        expect(
          (_redeem(w.controller, approval) as ApprovalRefused).refusal,
          ApprovalRefusal.spent,
        );
        await pumpEventQueue();
        expect((await w.rows()).single.outcome, AcquisitionOutcome.cancelled);
      },
    );

    test('the audit cannot be written: no approval', () async {
      final w = _World(audit: _ThrowingStore());
      await w.open();
      expect(await w.controller.confirm(), isNull);
      expect(w.tokens, isEmpty);
      expect(w.ready.message, AcquisitionStrings.generic);
    });

    test('the default token is 128 random bits, base64url, never repeated', () {
      final seen = <String>{};
      for (var i = 0; i < 2000; i++) {
        final t = secureConfirmationToken();
        expect(t, matches(RegExp(r'^[A-Za-z0-9_-]{22}$')));
        expect(seen.add(t), isTrue);
      }
    });
  });

  group('offline at confirm', () {
    test('offline at the tap: no sheet, no row', () async {
      final w = _World();
      await w.controller.load();
      w.connectivity.isOnline = false;
      expect(await w.controller.tapPrimaryAction(), ActionGate.offline);
      expect(w.ready.message, 'You are offline');
      expect(await w.rows(), isEmpty);
    });

    test(
      'connectivity lost while the sheet is open: no approval, no row',
      () async {
        final w = _World();
        await w.open();
        w.connectivity.isOnline = false;
        expect(await w.controller.confirm(), isNull);
        expect(w.ready.message, 'You are offline');
        expect(w.tokens, isEmpty);
        expect(await w.rows(), isEmpty);
        w.connectivity.isOnline = true;
        expect(await w.controller.tapPrimaryAction(), ActionGate.confirm);
      },
    );
  });

  group('a failed library lookup offers no spend', () {
    test('retryable, no button, no sheet', () async {
      final w = _World(libraryFails: true);
      await w.controller.load();
      final action = w.ready.decision.action;
      expect(action, isA<LibraryUnknownAction>());
      expect(action.isButton, isFalse);
      expect(action.spends, isFalse);
      expect(w.ready.libraryUnavailable, isTrue);
      expect(w.ready.canRetry, isTrue);
      expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
      expect(await w.rows(), isEmpty);
    });

    test('retry asks the library again; the spend comes back', () async {
      final w = _World(libraryFails: true);
      await w.controller.load();
      w.library.fails = false;
      await w.controller.retry();
      expect(w.library.calls, 2);
      expect(w.details.calls, 1);
      expect(w.ready.decision.action, isA<UseCreditsAction>());
      expect(w.ready.canRetry, isFalse);
    });

    test('retry finding the book offers Play', () async {
      final w = _World(libraryFails: true, library: {'d1'});
      await w.controller.load();
      w.library.fails = false;
      await w.controller.retry();
      expect(w.ready.decision.action, isA<PlayAction>());
    });

    test('a free title stays downloadable', () async {
      final w = _World(libraryFails: true)
        ..detailsNow = const AcquisitionDetails(methods: ['free']);
      await w.controller.load();
      expect(w.ready.decision.action, isA<DownloadFreeAction>());
    });
  });

  group('confirmation-never-skipped', () {
    // Every public way to drive the controller except confirm().
    final ops = <String, Future<void> Function(_World)>{
      'load': (w) => w.controller.load(),
      'retry': (w) => w.controller.retry(),
      'refreshAccount': (w) => w.controller.refreshAccount(),
      'checkAgain': (w) => w.controller.checkAgain(),
      'startSignIn': (w) => w.controller.startSignIn(),
      'tap': (w) => w.controller.tapPrimaryAction(),
      'cancel': (w) => w.controller.cancelConfirmation(),
      'cancelPreparing': (w) async => w.controller.cancelPreparing(),
      'wait61': (w) async => w.clock.advance(_s * 61),
      'flipOnline': (w) async =>
          w.connectivity.isOnline = !w.connectivity.isOnline,
      'dispose': (w) async => w.controller.dispose(),
    };

    test(
      'no sequence of public calls without confirm() yields a spend',
      () async {
        final names = ops.keys.toList();
        var sequences = 0;
        Future<void> run(List<String> seq) async {
          final w = _World();
          final seen = <AcquisitionState>[];
          final sub = w.controller.changes.listen(seen.add);
          for (final op in seq) {
            await ops[op]!(w);
          }
          await pumpEventQueue();
          await sub.cancel();
          sequences++;
          expect(w.tokens, isEmpty, reason: '$seq');
          expect(
            seen.whereType<AcquisitionConfirmed>(),
            isEmpty,
            reason: '$seq',
          );
          expect(w.controller.state, isNot(isA<AcquisitionConfirmed>()));
          for (final row in await w.rows()) {
            expect(row.outcome, AcquisitionOutcome.cancelled, reason: '$seq');
          }
        }

        Future<void> all(List<String> prefix, int depth) async {
          await run(prefix);
          if (depth == 0) return;
          for (final n in names) {
            await all([...prefix, n], depth - 1);
          }
        }

        await all(const [], 4);
        final n = names.length;
        expect(sequences, 1 + n + n * n + n * n * n + n * n * n * n);
      },
    );

    test('the controller has no other public member than these', () {
      final body = _classBody(_controllerCode(), 'AcquisitionController');
      final members = _members(body);
      final public = {
        for (final MapEntry(:key, :value) in members.entries)
          if (!key.startsWith('_') && key != 'AcquisitionController')
            key: value,
      };
      // A new member must be added here only after it is shown not to
      // reach an approval without confirm() (and added to `ops` above).
      expect(public.keys.toSet(), {
        'title',
        'header',
        'searchBadge',
        'state',
        'changes',
        'load',
        'retry',
        'checkAgain',
        'startSignIn',
        'startDownload',
        'cancelPreparing',
        // SRD-344: follow the queue; neither touches an approval.
        'downloadWithdrawn',
        'downloadFinished',
        'refreshAccount',
        'tapPrimaryAction',
        'cancelConfirmation',
        'confirm',
        'acquire',
        'redeemApproval',
        'dispose',
      });
      // acquire and redeemApproval consume an approval; only confirm makes
      // one.
      final producers = [
        for (final MapEntry(:key, :value) in public.entries)
          if (value.contains('SpendApproval') &&
              key != 'redeemApproval' &&
              key != 'acquire')
            key,
      ];
      expect(producers, ['confirm']);
      expect(public['confirm'], startsWith('Future<SpendApproval?> confirm'));
      expect(
        public['acquire'],
        startsWith('Future<AcquisitionState> acquire(SpendApproval approval)'),
      );
    });

    test('approvals and redemptions cannot be made outside the controller', () {
      final code = _controllerCode();
      for (final type in ['SpendApproval', 'ApprovalRedeemed']) {
        final declaration = RegExp(
          '^(.*)\\bclass\\s+$type\\b',
          multiLine: true,
        ).allMatches(code).toList();
        expect(
          [for (final d in declaration) d[1]!.trim()],
          ['final'],
          reason: type,
        );
        final body = _classBody(code, type);
        final constructors = RegExp(
          '^\\s*(const\\s+|factory\\s+|external\\s+)*$type\\s*(\\.\\s*[\\w\$]+)?\\s*\\(',
          multiLine: true,
        ).allMatches(body).map((m) => m[0]!.trim().replaceAll('const ', ''));
        expect(constructors, ['$type._('], reason: type);
        for (final banned in ['factory', 'copyWith', 'fromJson', 'static ']) {
          expect(body, isNot(contains(banned)), reason: '$type: $banned');
        }
      }
      // Only confirm() calls the private constructor.
      final confirmAt = code.indexOf('Future<SpendApproval?> confirm(');
      expect(confirmAt, isNonNegative);
      final confirmBody = _block(code, confirmAt);
      expect('SpendApproval._('.allMatches(code), hasLength(2));
      expect('SpendApproval._('.allMatches(confirmBody), hasLength(1));
      // The token leaves only through a redemption.
      expect('ApprovalRedeemed._('.allMatches(code), hasLength(2));

      final params = _constructorParameters(code);
      expect(params, {
        'title',
        'header',
        '_details',
        '_account',
        '_library',
        '_connectivity',
        '_clock',
        '_audit',
        '_acquirer',
        '_entitlement',
        '_generations',
        'newToken',
        'searchBadge',
        '_authority',
        '_pending',
        '_signIn',
        '_downloads',
      });
      for (final p in params) {
        expect(_suspicious.hasMatch(p), isFalse, reason: p);
      }
    });

    test('no setting, parameter or name suggests skipping', () {
      final dir = Directory(_acquisitionDir);
      final files = dir.listSync().whereType<File>().where(
        (f) => f.path.endsWith('.dart'),
      );
      expect(files, isNotEmpty);
      for (final file in files) {
        final code = file
            .readAsStringSync()
            .replaceAll(RegExp(r'//.*'), '')
            .replaceAll(RegExp(r"'(?:[^'\\\n]|\\.)*'"), "''");
        for (final m in RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*').allMatches(code)) {
          expect(
            _suspicious.hasMatch(m[0]!),
            isFalse,
            reason: '${file.path}: identifier ${m[0]}',
          );
        }
      }
      final controller = File('$_acquisitionDir/acquisition_controller.dart')
          .readAsStringSync()
          .replaceAll(RegExp(r'//.*'), '');
      expect(
        'SpendApproval._('.allMatches(controller).length,
        2,
        reason: 'the declaration and the one call in confirm()',
      );
    });
  });

  group('one tap sequence never yields two usable approvals (property)', () {
    test('random sequences, any interleaving', () async {
      final rnd = Random(205);
      final opNames = [
        'load',
        'tap',
        'tap',
        'cancel',
        'confirm',
        'confirm',
        'doubleConfirm',
        'redeem',
        'redeemAll',
        'wait61',
        'wait30',
        'flipOnline',
        'refresh',
        'retry',
        'costUp',
      ];
      for (var run = 0; run < 400; run++) {
        final w = _World();
        await w.controller.load();
        final approvals = <SpendApproval>[];
        var redeemed = 0;
        final redeemedApprovals = <SpendApproval>{};
        final length = 1 + rnd.nextInt(14);
        final seq = <String>[];
        for (var i = 0; i < length; i++) {
          final op = opNames[rnd.nextInt(opNames.length)];
          seq.add(op);
          switch (op) {
            case 'load':
              await w.controller.load();
            case 'tap':
              await w.controller.tapPrimaryAction();
            case 'cancel':
              await w.controller.cancelConfirmation();
            case 'confirm':
              if (await w.controller.confirm() case final a?) approvals.add(a);
            case 'doubleConfirm':
              final both = await Future.wait([
                w.controller.confirm(),
                w.controller.confirm(),
              ]);
              approvals.addAll(both.whereType<SpendApproval>());
            case 'redeem' || 'redeemAll':
              for (final a in approvals) {
                final times = op == 'redeemAll' ? 3 : 1;
                for (var k = 0; k < times; k++) {
                  if (_redeem(w.controller, a) is ApprovalRedeemed) {
                    redeemed++;
                    expect(redeemedApprovals.add(a), isTrue, reason: '$seq');
                  }
                }
              }
            case 'wait61':
              w.clock.advance(_s * 61);
            case 'wait30':
              w.clock.advance(_s * 30);
            case 'flipOnline':
              w.connectivity.isOnline = !w.connectivity.isOnline;
            case 'refresh':
              await w.controller.refreshAccount();
            case 'retry':
              await w.controller.retry();
            case 'costUp':
              w.detailsNow = _credits(2);
          }
        }
        await pumpEventQueue();
        // A refused approval returns the controller to ready, so a later tap
        // can mint another; but never two usable ones at the same time, and
        // never two plugin calls.
        expect(redeemed, lessThanOrEqualTo(1), reason: '$seq');
        expect(w.tokens.toSet(), hasLength(w.tokens.length), reason: '$seq');
        expect(w.tokens, hasLength(approvals.length), reason: '$seq');
        final rows = await w.rows();
        expect(
          rows.where((r) => r.outcome != AcquisitionOutcome.cancelled),
          hasLength(approvals.length),
          reason: '$seq',
        );
        expect(
          rows.where((r) => r.outcome == AcquisitionOutcome.pending).length,
          lessThanOrEqualTo(1),
          reason: '$seq',
        );
      }
    });
  });
}
