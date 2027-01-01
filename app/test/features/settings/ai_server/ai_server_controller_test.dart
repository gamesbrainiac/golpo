/// The app's side of the user's AI server: what is stored, when a model is
/// handed out and when it is taken back (add-book-summaries D3, D4, D14, D17).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo/platform/local_network/local_network_access.dart';
import 'package:golpo/platform/secure_storage/flutter_secure_key_value_store.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../../../support/ai_server_harness.dart';

const _otherAddress = 'http://192.168.1.77:11434/v1';

Matcher _fails(AiServerFailure failure) => throwsA(
  isA<AiServerException>().having((e) => e.failure, 'failure', failure),
);

void main() {
  late AiServerLab lab;
  late ProviderContainer container;

  setUp(() async => lab = await AiServerLab.start());

  /// The app after a start, with what the storage holds.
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
  String? inUse() => container.read(aiServerProvider).value?.inUse?.id;
  Future<SummaryAnswer> ask(SummaryModel model) =>
      model.answer(instruction: 'Summarise.', text: 'Chapter 1.');

  /// An answer that is being waited for on the server.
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

  test('the app keeps it in the secure storage of the device', () {
    final app = ProviderContainer();
    addTearDown(app.dispose);
    expect(
      app.read(aiServerSecureStoreProvider),
      isA<FlutterSecureKeyValueStore>(),
    );
  });

  test('a complete setup gives a model that answers', () async {
    await seedAiServer(lab.store);
    await SecureAiServerStore.before(lab.store).writeContextTokens(16384);
    await open();
    expect(model()!.name, 'gemma4:12b');
    expect(model()!.contextTokens, 16384);
    lab.answer = chatAnswer('A summary.');
    expect((await ask(model()!)).text, 'A summary.');
    expect(lab.connected, ['192.168.1.20:11434']);
    expect(lab.seen.single.authorization, 'Bearer $secretToken');
  });

  test('there is no model while anything is missing', () async {
    expect((await open()).address, isNull);
    expect(model(), isNull);
    await controller().saveServer(inUse(), homeAddress);
    expect(model(), isNull);
    await controller().chooseModel(inUse()!, 'gemma4:12b');
    expect(model(), isNull);
    await controller().giveConsent(inUse()!, setup().address!);
    expect(model(), isNotNull);
    expect(model()!.contextTokens, defaultContextTokens);
    await controller().withdrawConsent(inUse()!);
    expect(model(), isNull);
    expect(lab.connected, isEmpty);
  });

  test('another host removes token, consent, model and context', () async {
    await seedAiServer(lab.store);
    await SecureAiServerStore.before(lab.store).writeContextTokens(8192);
    await open();
    await controller().saveServer(inUse(), _otherAddress);
    expect(lab.store.items, {
      'golpo.ai-server.first.address': _otherAddress,
      'golpo.ai-server.first.name': '192.168.1.77',
    });
    expect(setup().hasToken, isFalse);
    expect(model(), isNull);
    await controller().listModels(inUse()!);
    expect(lab.connected, ['192.168.1.77:11434']);
    expect(lab.seen.single.authorization, isNull);
  });

  test('another path keeps them, with a new model', () async {
    await seedAiServer(lab.store);
    await open();
    final before = model();
    await controller().saveServer(inUse(), '$homeOrigin/api/v1');
    expect((setup().hasToken, setup().hasConsent), (true, true));
    expect(model(), isNot(same(before)));
    expect(model()!.name, 'gemma4:12b');
    await expectLater(ask(before!), _fails(AiServerFailure.cancelled));
    expect(lab.connected, isEmpty);
  });

  group('ends what is running and what was handed out:', () {
    final changes = <String, Future<void> Function(AiServerController)>{
      'another address': (c) => c.saveServer(firstAiSourceId, _otherAddress),
      'another token': (c) =>
          c.saveServer(firstAiSourceId, homeAddress, token: 'another'),
      'no token': (c) => c.removeToken(firstAiSourceId),
      'another model': (c) => c.chooseModel(firstAiSourceId, 'qwen3.5:4b'),
      'another context size': (c) =>
          c.chooseContextTokens(firstAiSourceId, 8192),
      'no consent': (c) => c.withdrawConsent(firstAiSourceId),
      'removing it': (c) => c.remove(firstAiSourceId),
    };
    for (final MapEntry(key: name, value: change) in changes.entries) {
      test(name, () async {
        await seedAiServer(lab.store);
        await open();
        final before = model()!;
        final answer = await running();
        final done = change(controller());
        // At once, before anything has been written.
        expect(model(), isNull);
        await expectLater(answer, _fails(AiServerFailure.cancelled));
        await done;
        await expectLater(ask(before), _fails(AiServerFailure.cancelled));
        expect(lab.seen, hasLength(1));
      });
    }

    test('the end of the app', () async {
      await seedAiServer(lab.store);
      await open();
      final answer = await running();
      container.dispose();
      await expectLater(answer, _fails(AiServerFailure.cancelled));
    });
  });

  test('the caller can stop one answer and keep the model', () async {
    await seedAiServer(lab.store);
    await open();
    final cancel = CancelToken()..cancel();
    await expectLater(
      model()!.answer(instruction: 'a', text: 'b', cancel: cancel),
      _fails(AiServerFailure.cancelled),
    );
    lab.answer = chatAnswer('A summary.');
    expect((await ask(model()!)).text, 'A summary.');
  });

  test('what changes nothing leaves a running answer alone', () async {
    await seedAiServer(lab.store);
    await open();
    final answer = await running();
    await controller().saveServer(inUse(), homeAddress);
    await controller().chooseModel(inUse()!, 'gemma4:12b');
    await controller().chooseContextTokens(inUse()!, defaultContextTokens);
    await expectLater(
      controller().saveServer(inUse(), 'http://8.8.8.8/v1'),
      _fails(AiServerFailure.needsHttps),
    );
    await expectLater(
      controller().saveServer(inUse(), _otherAddress, token: 'with a space'),
      _fails(AiServerFailure.invalidToken),
    );
    expect(setup().address!.origin, homeOrigin);
    lab.hold!.complete();
    lab.hold = null;
    expect((await answer).text, 'A summary.');
  });

  test('the list of models needs no consent and sends no text', () async {
    await open();
    await controller().saveServer(inUse(), homeAddress, token: secretToken);
    expect(await controller().listModels(inUse()!), [
      'gemma4:12b',
      'qwen3.5:4b',
    ]);
    final request = lab.seen.single;
    expect((request.method, request.path), ('GET', '/v1/models'));
    expect(request.authorization, 'Bearer $secretToken');
    expect(request.body, isEmpty);
  });

  test('removing the server stops a running test', () async {
    await seedAiServer(lab.store);
    await open();
    lab.hold = Completer();
    addTearDown(() => lab.hold!.complete());
    final models = controller().listModels(inUse()!);
    final stopped = expectLater(models, _fails(AiServerFailure.cancelled));
    while (lab.seen.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await controller().remove(inUse()!);
    await stopped;
    expect(lab.store.items, isEmpty);
    expect(setup().address, isNull);
  });

  test('changes that overlap end with the last one', () async {
    await seedAiServer(lab.store, model: null, consent: false);
    await open();
    final c = controller();
    const id = firstAiSourceId;
    await Future.wait([
      c.saveServer(id, _otherAddress, token: secretToken),
      c.chooseModel(id, 'gemma4:12b'),
      c.giveConsent(id, AiServerAddress.parse(_otherAddress)),
      c.remove(id),
    ]);
    expect(lab.store.items, isEmpty);
    expect(model(), isNull);
  });

  test('nothing is stored for a source that was removed', () async {
    await seedAiServer(lab.store);
    await open();
    final c = controller();
    const id = firstAiSourceId;
    final removed = c.remove(id);
    for (final late in [
      () => c.saveServer(id, _otherAddress, token: secretToken),
      () => c.chooseModel(id, 'qwen3.5:4b'),
      () => c.chooseContextTokens(id, 8192),
      () => c.giveConsent(id, AiServerAddress.parse(homeAddress)),
      () => c.rename(id, 'Mine'),
      () => c.setPreparing(id, on: true),
      () => c.use(id),
      () => c.listModels(id),
    ]) {
      await expectLater(late(), _fails(AiServerFailure.cancelled));
    }
    await removed;
    expect(lab.store.items, isEmpty);
    expect(setup().sources, isEmpty);
    expect(lab.connected, isEmpty);
  });

  group('a withdrawal that cannot be written', () {
    Future<void> failToWithdraw() async {
      lab.store.failNext(
        SecureStoreOperation.delete,
        SecureStoreFailure.unavailable,
      );
      await expectLater(
        controller().withdrawConsent(inUse()!),
        throwsA(isA<SecureStoreException>()),
      );
    }

    void expectUnfinished() {
      expect(model(), isNull);
      expect(setup().hasConsent, isFalse);
      expect(setup().isWithdrawalUnfinished, isTrue);
      expect(lab.store.items, contains('golpo.ai-server.first.consent'));
    }

    setUp(() async {
      await seedAiServer(lab.store);
      await open();
      expect(model(), isNotNull);
      await failToWithdraw();
    });

    test('counts, and can be tried again', () async {
      expectUnfinished();
      await controller().chooseContextTokens(inUse()!, 8192);
      expectUnfinished();
      await failToWithdraw();
      expectUnfinished();
      await controller().withdrawConsent(inUse()!);
      expect(lab.store.items, isNot(contains('golpo.ai-server.first.consent')));
      expect(setup().isWithdrawalUnfinished, isFalse);
      expect(model(), isNull);
    });

    test('counts after a restart too', () async {
      container.dispose();
      await open();
      expectUnfinished();
      await controller().withdrawConsent(inUse()!);
      expect(setup().isWithdrawalUnfinished, isFalse);
      container.dispose();
      await open();
      expect((setup().hasConsent, model()), (false, null));
      expect(setup().isWithdrawalUnfinished, isFalse);
    });

    test('ends when the user agrees again, for good', () async {
      container.dispose();
      await open();
      await controller().giveConsent(inUse()!, setup().address!);
      expect(model(), isNotNull);
      expect(setup().isWithdrawalUnfinished, isFalse);
      container.dispose();
      await open();
      expect(model(), isNotNull);
    });
  });

  test('a withdrawal from a storage that is locked can be retried', () async {
    await seedAiServer(lab.store);
    await open();
    lab.store.failure = SecureStoreFailure.locked;
    await expectLater(
      controller().withdrawConsent(inUse()!),
      throwsA(isA<SecureStoreException>()),
    );
    expect((setup().isWithdrawalUnfinished, model()), (true, null));
    lab.store.failure = null;
    await controller().withdrawConsent(inUse()!);
    expect((setup().isWithdrawalUnfinished, model()), (false, null));
    expect(lab.store.items, isNot(contains('golpo.ai-server.first.consent')));
  });

  test('removing that fails halfway hands out no model later', () async {
    await seedAiServer(lab.store);
    await open();
    lab.store.failNext(
      SecureStoreOperation.delete,
      SecureStoreFailure.unavailable,
    );
    await expectLater(
      controller().remove(inUse()!),
      throwsA(isA<SecureStoreException>()),
    );
    void expectUnfinished() {
      expect((setup().inUse, model()), (null, null));
      expect(setup().sources.single.isRemovalUnfinished, isTrue);
      expect(setup().sources.single.hasToken, isFalse);
      expect(lab.store.items, contains('golpo.ai-server.first.token'));
    }

    expectUnfinished();
    // The next start tries the rest again; here it fails once more.
    container.dispose();
    lab.store.failNext(
      SecureStoreOperation.delete,
      SecureStoreFailure.unavailable,
    );
    await open();
    expectUnfinished();
    await controller().remove(firstAiSourceId);
    expect(lab.store.items, isEmpty);
    expect(setup().sources, isEmpty);
  });

  test('a removal that failed halfway ends with the next start', () async {
    await seedAiServer(lab.store);
    await open();
    lab.store.failNext(
      SecureStoreOperation.delete,
      SecureStoreFailure.unavailable,
    );
    await expectLater(
      controller().remove(firstAiSourceId),
      throwsA(isA<SecureStoreException>()),
    );
    container.dispose();
    expect((await open()).sources, isEmpty);
    expect(lab.store.items, isEmpty);
  });

  group('after the app was deleted and installed again', () {
    setUp(() async {
      await seedAiServer(lab.store);
      await SecureAiServerStore.before(lab.store).writeContextTokens(8192);
      lab.store.seed('golpo.plugin.other', 'stays');
      expect(lab.store.items, hasLength(6));
      // The library goes with the app; iOS keeps the keychain.
      lab.settings.values.clear();
    });

    test('nothing of the server is left', () async {
      expect((await open()).address, isNull);
      expect(model(), isNull);
      expect(lab.store.items, {'golpo.plugin.other': 'stays'});
    });

    test('what is set up then stays over a restart', () async {
      await open();
      await controller().saveServer(inUse(), homeAddress, token: 'new-token');
      container.dispose();
      final again = await open();
      expect(again.address!.origin, homeOrigin);
      expect((again.hasToken, again.hasConsent), (true, false));
    });

    test('nothing is used, sent or saved while it cannot be wiped', () async {
      lab.store.failNext(
        SecureStoreOperation.delete,
        SecureStoreFailure.unavailable,
      );
      await expectLater(open(), throwsA(isA<SecureStoreException>()));
      for (final use in [
        () => controller().listModels(firstAiSourceId),
        () => controller().saveServer(inUse(), _otherAddress),
      ]) {
        lab.store.failNext(
          SecureStoreOperation.delete,
          SecureStoreFailure.unavailable,
        );
        await expectLater(use(), throwsA(isA<SecureStoreException>()));
      }
      expect(model(), isNull);
      expect(lab.connected, isEmpty);
      expect(lab.store.items.values, isNot(contains(_otherAddress)));
      await controller().saveServer(inUse(), _otherAddress);
      expect(lab.store.items, {
        'golpo.plugin.other': 'stays',
        'golpo.ai-server.${inUse()}.address': _otherAddress,
        'golpo.ai-server.${inUse()}.name': '192.168.1.77',
      });
    });
  });

  test('a storage that is locked gives no model, and an error', () async {
    await seedAiServer(lab.store);
    lab.store.failure = SecureStoreFailure.locked;
    await expectLater(open(), throwsA(isA<SecureStoreException>()));
    expect(model(), isNull);
    lab.store.failure = null;
    container.invalidate(aiServerProvider);
    await container.read(aiServerProvider.future);
    expect(model(), isNotNull);
  });

  test('a token that can no longer be read can be entered again', () async {
    await seedAiServer(lab.store);
    await open();
    lab.store.corrupt('golpo.ai-server.first.token');
    expect((await open()).hasToken, isFalse);
    await controller().saveServer(inUse(), homeAddress, token: 'new-token');
    expect(setup().hasToken, isTrue);
  });

  test('a context size that is none of the choices is the default', () async {
    await seedAiServer(lab.store);
    await open();
    for (final odd in ['', '-1', '99999999999', 'many']) {
      lab.store.seed('golpo.ai-server.first.context', odd);
      expect((await open()).contextTokens, defaultContextTokens, reason: odd);
    }
  });

  group('a request without a question of the system', () {
    late bool Function() isNoted;
    setUp(
      () =>
          isNoted = () =>
              lab.store.items.keys.any((key) => key.endsWith('.reached')),
    );

    Future<bool> canConnect() => controller().canConnectWithoutQuestion();

    /// The note is written after the answer is there.
    Future<void> noted() async {
      for (var i = 0; i < 100 && !isNoted(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(isNoted(), isTrue);
    }

    test(
      'is always possible where nothing is asked, and notes nothing',
      () async {
        await seedAiServer(lab.store);
        await open();
        expect(await canConnect(), isTrue);
        await controller().listModels(inUse()!);
        await pumpEventQueue();
        expect(isNoted(), isFalse);
      },
    );

    test('is not possible at home while Android has not allowed it', () async {
      lab.network.now = LocalNetworkStatus.notAllowed;
      await seedAiServer(lab.store);
      await open();
      expect(await canConnect(), isFalse);
      lab.names['ai.example'] = ['93.184.216.34'];
      await controller().saveServer(inUse(), 'https://ai.example/v1');
      expect(await canConnect(), isTrue);
    });

    test('is possible on iOS once the server was reached, until another one '
        'is entered', () async {
      lab.network.now = LocalNetworkStatus.askedOnConnect;
      await seedAiServer(lab.store);
      await open();
      expect(await canConnect(), isFalse);
      lab.down = true;
      await expectLater(controller().listModels(inUse()!), throwsA(anything));
      await pumpEventQueue();
      expect(await canConnect(), isFalse);
      lab.down = false;
      await controller().listModels(inUse()!);
      await noted();
      expect(await canConnect(), isTrue);
      // Also when a model is chosen, and after a restart.
      await controller().chooseModel(inUse()!, 'qwen3.5:4b');
      expect(await canConnect(), isTrue);
      await open();
      expect(await canConnect(), isTrue);
      await controller().saveServer(inUse(), _otherAddress);
      expect(isNoted(), isFalse);
      expect(await canConnect(), isFalse);
    });

    test('is possible on iOS after a summary too', () async {
      lab.network.now = LocalNetworkStatus.askedOnConnect;
      await seedAiServer(lab.store);
      await open();
      lab.answer = chatAnswer('A summary.');
      await ask(model()!);
      await noted();
      expect(await canConnect(), isTrue);
    });

    test('is not possible on iOS when the name leads home only now', () async {
      lab.network.now = LocalNetworkStatus.askedOnConnect;
      lab.names['box.example'] = ['93.184.216.34'];
      await seedAiServer(lab.store, address: 'https://box.example/v1');
      await SecureAiServerStore.before(lab.store)
          .writeReached(AiServerReached.elsewhere);
      await open();
      expect(await canConnect(), isTrue);
      lab.names['box.example'] = ['192.168.1.9'];
      expect(await canConnect(), isFalse);
      lab.names.clear();
      expect(await canConnect(), isFalse, reason: 'it may lead home');
    });
  });

  group('"Prepare while charging" is switched off', () {
    bool isOn() => setup().isPreparing;

    setUp(() async {
      lab.settings.values[summariesAheadSettingKey] = 'true';
      await seedAiServer(lab.store);
      await open();
    });

    test('with the server', () async {
      await controller().remove(inUse()!);
      expect(isOn(), isFalse);
      await controller().saveServer(inUse(), homeAddress);
      expect(isOn(), isFalse);
    });

    test('with another scheme, host or port', () async {
      await controller().saveServer(inUse(), _otherAddress);
      expect(isOn(), isFalse);
    });

    test('not with another path, token or model', () async {
      await controller().saveServer(
        inUse(),
        '$homeOrigin/v2',
        token: 'another',
      );
      await controller().chooseModel(inUse()!, 'qwen3.5:4b');
      await controller().withdrawConsent(inUse()!);
      expect(isOn(), isTrue);
    });
  });
}
