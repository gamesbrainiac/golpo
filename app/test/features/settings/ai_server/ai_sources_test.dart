/// Several AI sources, one in use (add-book-summaries design D22): what belongs
/// to one is never used for another, and nothing falls back to another.
@Tags(['security'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../../../support/ai_server_harness.dart';

const _otherAddress = 'http://192.168.1.77:11434/v1';
const _otherToken = 'other-key-4712'; // gitleaks:allow

Matcher _fails(AiServerFailure failure) => throwsA(
  isA<AiServerException>().having((e) => e.failure, 'failure', failure),
);

void main() {
  late AiServerLab lab;
  late ProviderContainer container;

  setUp(() async => lab = await AiServerLab.start());

  Future<AiServerSetup> open() {
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: lab.overrides,
    );
    addTearDown(container.dispose);
    container.listen(summaryModelProvider, (_, _) {});
    return container.read(aiServerProvider.future);
  }

  AiServerController controller() => container.read(aiServerProvider.notifier);
  SummaryModel? model() => container.read(summaryModelProvider);
  AiServerSetup setup() => container.read(aiServerProvider).value!;
  AiSource source(String id) => setup().sourceOf(id)!;
  Future<AiSourceList> list() async =>
      (await AiServerRecord(lab.settings).read())!;
  Future<SummaryAnswer> ask(SummaryModel model) =>
      model.answer(instruction: 'Summarise.', text: 'Chapter 1.');

  Future<void> seed(
    String id, {
    String address = homeAddress,
    String? token = secretToken,
    String? model = 'gemma4:12b',
    bool consent = true,
    bool inUse = false,
    bool isPreparing = false,
    int? contextTokens,
  }) => seedAiSource(
    lab.store,
    lab.settings,
    id,
    address: address,
    token: token,
    model: model,
    consent: consent,
    inUse: inUse,
    isPreparing: isPreparing,
    contextTokens: contextTokens,
  );

  /// `a`, in use, and `b`, both complete.
  Future<void> openTwo({
    String otherAddress = _otherAddress,
    bool consent = true,
  }) async {
    await seed('a', inUse: true);
    await seed(
      'b',
      address: otherAddress,
      token: _otherToken,
      model: 'qwen3.5:4b',
      contextTokens: 32768,
      consent: consent,
    );
    await open();
  }

  Future<Future<SummaryAnswer>> running() async {
    lab
      ..answer = chatAnswer('A summary.')
      ..hold = Completer();
    addTearDown(() => lab.hold?.complete());
    final before = lab.seen.length;
    final answer = ask(model()!);
    answer.ignore();
    while (lab.seen.length == before) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return answer;
  }

  void failDelete() => lab.store.failNext(
    SecureStoreOperation.delete,
    SecureStoreFailure.unavailable,
  );

  for (final (where, address) in [
    ('at different addresses', _otherAddress),
    ('at the same address', homeAddress),
  ]) {
    test('each of two sources $where uses only its own', () async {
      await openTwo(otherAddress: address);
      lab.answer = chatAnswer('A summary.');
      expect((model()!.name, model()!.contextTokens), ('gemma4:12b', 4096));
      await ask(model()!);
      await controller().use('b');
      expect((model()!.name, model()!.contextTokens), ('qwen3.5:4b', 32768));
      await ask(model()!);
      lab.answer = modelList(['m']);
      await controller().listModels('a');
      await controller().listModels('b');
      expect(lab.seen.map((s) => s.authorization), [
        'Bearer $secretToken',
        'Bearer $_otherToken',
        'Bearer $secretToken',
        'Bearer $_otherToken',
      ]);
    });

    test('the consent and its withdrawal $where are of one source', () async {
      await openTwo(otherAddress: address, consent: false);
      expect((source('a').hasConsent, source('b').hasConsent), (true, false));
      await controller().use('b');
      expect(model(), isNull);
      // For a source, and not for an address.
      await controller().giveConsent('b', AiServerAddress.parse(address));
      expect(model()!.name, 'qwen3.5:4b');
      await controller().withdrawConsent('b');
      expect((source('a').hasConsent, source('b').hasConsent), (true, false));
      expect(model(), isNull);
      await controller().use('a');
      expect(model()!.name, 'gemma4:12b');
      failDelete();
      await expectLater(
        controller().withdrawConsent('a'),
        throwsA(isA<SecureStoreException>()),
      );
      await controller().giveConsent('b', AiServerAddress.parse(address));
      container.dispose();
      await open();
      expect(source('a').isWithdrawalUnfinished, isTrue);
      expect((source('a').hasConsent, source('b').hasConsent), (false, true));
      expect(model(), isNull);
      expect(lab.connected, isEmpty);
    });
  }

  test('a source without a token sends none of another', () async {
    await seed('a', inUse: true);
    await seed('b', token: null);
    await open();
    await controller().use('b');
    lab.answer = chatAnswer('A summary.');
    await ask(model()!);
    await controller().listModels('b').then((_) {}, onError: (_) {});
    expect(lab.seen, hasLength(2));
    expect(lab.seen.map((s) => s.authorization), everyElement(isNull));
  });

  test('a consent for the address of another source is none', () async {
    await openTwo(consent: false);
    await controller().giveConsent('b', AiServerAddress.parse(homeAddress));
    expect(source('b').hasConsent, isFalse);
  });

  test('changes of one source leave what the others have', () async {
    await openTwo(otherAddress: homeAddress);
    final ofA = {
      for (final MapEntry(:key, :value) in lab.store.items.entries)
        if (key.contains('.a.')) key: value,
    };
    await controller().chooseModel('b', 'another');
    await controller().chooseContextTokens('b', 8192);
    await controller().removeToken('b');
    await controller().setPreparing('b', on: true);
    await controller().saveServer('b', _otherAddress, token: 'new');
    await controller().remove('b');
    expect(lab.store.items, ofA);
    expect(source('a').isPreparing, isFalse);
  });

  group('choosing another source', () {
    test('ends what runs, and the model of before is dead for good', () async {
      await openTwo();
      final before = model()!;
      final answer = await running();
      final done = controller().use('b');
      // At once, before anything has been written.
      expect(model(), isNull);
      await expectLater(answer, _fails(AiServerFailure.cancelled));
      await done;
      await expectLater(ask(before), _fails(AiServerFailure.cancelled));
      await controller().use('a');
      await expectLater(ask(before), _fails(AiServerFailure.cancelled));
      expect(model(), isNot(same(before)));
      expect(lab.seen, hasLength(1));
    });

    test('is kept over a restart, and the last of two taps counts', () async {
      await openTwo();
      await Future.wait([controller().use('b'), controller().use('a')]);
      expect(setup().inUse!.id, 'a');
      await controller().use('b');
      container.dispose();
      expect((await open()).inUse!.id, 'b');
      expect(model()!.name, 'qwen3.5:4b');
    });

    test('the one in use again changes nothing', () async {
      await openTwo();
      final before = model();
      await controller().use('a');
      expect(model(), same(before));
    });

    test('a server that is down is not replaced by the other', () async {
      await openTwo();
      lab.down = true;
      await expectLater(ask(model()!), _fails(AiServerFailure.cannotConnect));
      expect(setup().inUse!.id, 'a');
      expect(lab.connected.toSet(), {'192.168.1.20:11434'});
    });
  });

  test('what is changed at another source leaves a running answer '
      'alone', () async {
    await openTwo();
    final before = model();
    final answer = await running();
    final c = controller();
    await c.chooseModel('b', 'another');
    await c.chooseContextTokens('b', 8192);
    await c.withdrawConsent('b');
    await c.saveServer('b', homeAddress, token: 'x');
    await c.remove('b');
    final added = await c.saveServer(null, _otherAddress);
    await c.remove(added);
    // Nor do a name and the switch of the one in use.
    await c.rename('a', 'Mine');
    await c.setPreparing('a', on: true);
    expect(model(), same(before));
    lab.hold!.complete();
    lab.hold = null;
    expect((await answer).text, 'A summary.');
  });

  group('"Prepare while charging"', () {
    test('belongs to one source and follows the one in use', () async {
      await seed('a', inUse: true, isPreparing: true);
      await seed('b', address: _otherAddress);
      await open();
      final seen = <bool>[];
      final sub = AiServerRecord(lab.settings)
          .watchPreparing()
          .listen(seen.add);
      addTearDown(sub.cancel);
      await pumpEventQueue();
      await controller().use('b');
      await pumpEventQueue();
      expect(setup().isPreparing, isFalse);
      await controller().setPreparing('b', on: true);
      await controller().setPreparing('a', on: false);
      await pumpEventQueue();
      expect(seen, [true, false, true]);
      expect(setup().isPreparing, isTrue);
      await controller().remove('b');
      await pumpEventQueue();
      expect(seen.last, isFalse);
    });

    test('is off for a new address, before that is saved', () async {
      await seed('a', inUse: true, isPreparing: true);
      await open();
      lab.store.failNext(
        SecureStoreOperation.write,
        SecureStoreFailure.unavailable,
      );
      await expectLater(
        controller().saveServer('a', _otherAddress),
        throwsA(isA<SecureStoreException>()),
      );
      expect(source('a').isPreparing, isFalse);
    });
  });

  group('removing', () {
    test('deletes the key first, and nothing takes its place', () async {
      await openTwo();
      lab.store.journal.clear();
      final answer = await running();
      await controller().remove('a');
      await expectLater(answer, _fails(AiServerFailure.cancelled));
      expect(
        lab.store.journal.firstWhere((op) => !op.startsWith('read')),
        'delete golpo.ai-server.a.token',
      );
      expect(lab.store.items.keys, everyElement(contains('.b.')));
      expect(setup().sources.single.id, 'b');
      expect((setup().inUse, model()), (null, null));
      container.dispose();
      await open();
      expect((setup().inUse, model()), (null, null));
      // A new one is not taken either: the user picks.
      await controller().saveServer(null, homeAddress);
      expect(setup().inUse, isNull);
      await controller().use('b');
      expect(model(), isNotNull);
    });

    test('one that is not in use leaves the other in use', () async {
      await openTwo();
      await controller().remove('b');
      expect(setup().inUse!.id, 'a');
      expect(model(), isNotNull);
    });

    test('that fails halfway leaves a key that counts for nothing', () async {
      await openTwo();
      failDelete();
      await expectLater(
        controller().remove('a'),
        throwsA(isA<SecureStoreException>()),
      );
      expect(lab.store.items, contains('golpo.ai-server.a.token'));
      Future<void> expectDead() async {
        expect((setup().inUse, model()), (null, null));
        expect(source('a').isRemovalUnfinished, isTrue);
        expect(source('a').name, '192.168.1.20');
        for (final use in [
          () => controller().listModels('a'),
          () => controller().use('a'),
          () =>
              controller().giveConsent('a', AiServerAddress.parse(homeAddress)),
        ]) {
          await expectLater(use(), _fails(AiServerFailure.cancelled));
        }
      }

      await expectDead();
      container.dispose();
      failDelete();
      await open();
      await expectDead();
      expect(lab.connected, isEmpty);
      // The other one is not touched by it.
      await controller().use('b');
      expect(model(), isNotNull);
      await controller().remove('a');
      expect(setup().sources.single.id, 'b');
      expect(lab.store.items.keys, everyElement(contains('.b.')));
    });

    test('breaks off anywhere and is never undone', () async {
      // The seven items of it, one after the other.
      for (var kept = 0; kept < 7; kept++) {
        lab.store.items.keys.toList().forEach(lab.store.delete);
        lab.settings.values.clear();
        await openTwo();
        var left = kept;
        lab.store.delay = () async {
          if (lab.store.journal.last.startsWith('delete') && left-- == 0) {
            lab.store.failure = SecureStoreFailure.locked;
          }
        };
        await expectLater(
          controller().remove('a'),
          throwsA(isA<SecureStoreException>()),
        );
        expect(model(), isNull);
        container.dispose();
        lab.store
          ..delay = null
          ..failure = null;
        await open();
        expect(setup().sources.single.id, 'b', reason: 'after $kept');
        expect(setup().inUse, isNull);
        expect(lab.store.items.keys, everyElement(contains('.b.')));
        container.dispose();
      }
    });

    test('also takes the old copy of the server set up before', () async {
      await seedAiServer(lab.store);
      keepOldToken(lab.store);
      await open();
      expect(lab.store.items, contains('golpo.ai-server.token'));
      await controller().remove(firstAiSourceId);
      expect(lab.store.items, isEmpty);
    });

    test('a key takes its old copy along', () async {
      await seedAiServer(lab.store);
      keepOldToken(lab.store);
      await open();
      await controller().removeToken(firstAiSourceId);
      expect(
        lab.store.items.values,
        everyElement(isNot(contains(secretToken))),
      );
      expect(setup().modelName, 'gemma4:12b');
    });
  });

  group('adding', () {
    test('the first is in use, another is not', () async {
      await open();
      final first = await controller().saveServer(null, homeAddress);
      expect(setup().inUse!.id, first);
      final second = await controller().saveServer(
        null,
        homeAddress,
        token: _otherToken,
      );
      expect(second, isNot(first));
      expect(setup().inUse!.id, first);
      expect((setup().hasToken, source(second).hasToken), (false, true));
      expect(source(second).hasConsent, isFalse);
    });

    test('that fails leaves nothing behind', () async {
      await openTwo();
      final before = lab.store.items;
      // The address, the token and the name.
      for (var i = 0; i < 3; i++) {
        var left = i;
        lab.store.delay = () async {
          if (lab.store.journal.last.startsWith('write') && left-- == 0) {
            lab.store.failNext(
              SecureStoreOperation.write,
              SecureStoreFailure.unavailable,
            );
          }
        };
        await expectLater(
          controller().saveServer(null, _otherAddress, token: 'new'),
          throwsA(isA<SecureStoreException>()),
        );
        expect(lab.store.items, before);
        expect(setup().sources, hasLength(2));
        expect(model(), isNotNull);
      }
    });

    test('that is broken off is cleaned up with the next start', () async {
      await open();
      lab.store.delay = () async {
        if (lab.store.journal.last.endsWith('.name')) {
          lab.store.failure = SecureStoreFailure.locked;
        }
      };
      await expectLater(
        controller().saveServer(null, homeAddress, token: secretToken),
        throwsA(isA<SecureStoreException>()),
      );
      expect(lab.store.items.values, contains(contains(secretToken)));
      container.dispose();
      lab.store
        ..delay = null
        ..failure = null;
      expect((await open()).sources, isEmpty);
      expect(lab.store.items, isEmpty);
    });
  });

  group('names', () {
    test('are made up, with a number for doubles', () async {
      await open();
      final c = controller();
      final openAi = AiCompany.openAi.baseAddress;
      for (final address in [
        openAi,
        homeAddress,
        openAi,
        '$homeOrigin/other',
        openAi,
      ]) {
        await c.saveServer(null, address);
      }
      List<String> names() => [for (final s in setup().sources) s.name];
      expect(names(), [
        'OpenAI',
        '192.168.1.20',
        'OpenAI (2)',
        '192.168.1.20 (2)',
        'OpenAI (3)',
      ]);
      // They do not move up when one goes.
      await c.remove(setup().sources.first.id);
      expect(names()[1], 'OpenAI (2)');
      await c.saveServer(null, openAi);
      expect(names().last, 'OpenAI');
    });

    test('follow the address until the user gives one', () async {
      await seed('a', inUse: true);
      await open();
      await controller().saveServer('a', _otherAddress);
      expect(source('a').name, '192.168.1.77');
      await controller().rename('a', 'The box');
      await controller().saveServer('a', homeAddress);
      expect(source('a').name, 'The box');
      await controller().rename('a', '');
      expect(source('a').name, '192.168.1.20');
    });
  });

  test('a name that Golpo made up fits the address, wherever a change '
      'breaks off', () async {
    final openAi = AiCompany.openAi.baseAddress;
    final groq = AiCompany.groq.baseAddress;
    var breaks = 0;
    for (final chosen in [null, 'My account']) {
      for (var writes = 0; ; writes++) {
        lab.store.items.keys.toList().forEach(lab.store.delete);
        lab.settings.values.clear();
        await seed('a', address: openAi, inUse: true);
        await open();
        if (chosen != null) await controller().rename('a', chosen);
        var left = writes;
        lab.store.delay = () async {
          if (!lab.store.journal.last.startsWith('read') && left-- == 0) {
            lab.store.failure = SecureStoreFailure.locked;
          }
        };
        var isDone = true;
        try {
          await controller().saveServer('a', groq, token: 'gsk');
        } on SecureStoreException {
          isDone = false;
          breaks++;
        }
        lab.store
          ..delay = null
          ..failure = null;
        container.dispose();
        await open();
        void expectFits() => expect(
          source('a').name,
          chosen ?? AiCompany.forAddress(source('a').address)!.name,
          reason: 'after $writes writes',
        );
        expectFits();
        await controller().saveServer('a', groq, token: 'gsk');
        expect(source('a').address, AiCompany.groq.address);
        expectFits();
        container.dispose();
        if (isDone) break;
      }
    }
    expect(breaks, greaterThan(10));
  });

  test('a name that is missing is made up without a double', () async {
    await seed('a', inUse: true);
    await seed('b');
    await seed('c');
    await SecureAiServerStore(lab.store, 'a').writeName(null);
    await SecureAiServerStore(lab.store, 'c').writeName(null);
    await open();
    expect(setup().sources.map((s) => s.name), [
      '192.168.1.20 (2)',
      '192.168.1.20',
      '192.168.1.20 (3)',
    ]);
  });

  group('after the app was deleted and installed again', () {
    setUp(() async {
      await seedAiServer(lab.store);
      await seed('a', inUse: true);
      await seed('b', address: _otherAddress, token: _otherToken);
      lab.store.seed('golpo.plugin.other', 'stays');
      // The library goes with the app, and the list with it.
      lab.settings.values.clear();
      lab.store.journal.clear();
    });

    test('nothing of any source is left, the keys first', () async {
      expect((await open()).sources, isEmpty);
      expect(lab.store.items, {'golpo.plugin.other': 'stays'});
      final deleted = [
        for (final op in lab.store.journal)
          if (op.startsWith('delete')) op,
      ];
      final tokens = deleted.where((op) => op.endsWith('.token')).toList();
      expect(tokens, hasLength(4));
      expect(deleted.take(4), tokens);
    });

    test('a storage that is locked stops everything', () async {
      lab.store.failNext(SecureStoreOperation.list, SecureStoreFailure.locked);
      await expectLater(open(), throwsA(isA<SecureStoreException>()));
      expect(model(), isNull);
      expect(await AiServerRecord(lab.settings).isFreshInstall(), isTrue);
      container.dispose();
      expect((await open()).sources, isEmpty);
      expect(lab.store.items, {'golpo.plugin.other': 'stays'});
    });

    test('a storage that cannot list its keys loses what has a known '
        'place, and the rest is never found', () async {
      lab.store.canList = false;
      expect((await open()).sources, isEmpty);
      expect(
        lab.store.items.keys.where((k) => k.startsWith('golpo.ai-server.')),
        everyElement(matches(r'^golpo\.ai-server\.[ab]\.')),
      );
      final id = await controller().saveServer(null, homeAddress);
      expect(id, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect((setup().hasToken, setup().hasConsent), (false, false));
    });

    test('a damaged item of a plugin does not stop it', () async {
      lab.store.corrupt('golpo.plugin.other');
      expect((await open()).sources, isEmpty);
    });
  });

  test('a damaged list uses nothing and leaves nothing', () async {
    await seed('a', inUse: true);
    lab.settings.values[aiSourcesSettingKey] = '{"inUse":';
    expect((await open()).sources, isEmpty);
    expect(lab.store.items, isEmpty);
  });

  test('the library learns no address, name, model or key', () async {
    await openTwo();
    await controller().rename('b', 'The box');
    await controller().withdrawConsent('b');
    final stored = lab.settings.values.values.join('\n');
    for (final secret in [
      '192.168',
      'The box',
      'gemma4',
      'qwen',
      secretToken,
      _otherToken,
    ]) {
      expect(stored, isNot(contains(secret)));
    }
    expect((await list()).entries.map((e) => e.isWithdrawn), [false, true]);
  });
}
