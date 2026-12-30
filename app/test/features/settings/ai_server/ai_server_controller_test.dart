/// The app's side of the user's AI server: what is stored, when a model is
/// handed out and when it is taken back (add-book-summaries D3, D4, D14, D17).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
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
    await SecureAiServerStore(lab.store).writeContextTokens(16384);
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
    await controller().saveServer(homeAddress);
    expect(model(), isNull);
    await controller().chooseModel('gemma4:12b');
    expect(model(), isNull);
    await controller().giveConsent(setup().address!);
    expect(model(), isNotNull);
    expect(model()!.contextTokens, defaultContextTokens);
    await controller().withdrawConsent();
    expect(model(), isNull);
    expect(lab.connected, isEmpty);
  });

  test('another host removes token, consent, model and context', () async {
    await seedAiServer(lab.store);
    await SecureAiServerStore(lab.store).writeContextTokens(8192);
    await open();
    await controller().saveServer(_otherAddress);
    expect(lab.store.items.values, [_otherAddress]);
    expect(setup().hasToken, isFalse);
    expect(model(), isNull);
    await controller().listModels();
    expect(lab.connected, ['192.168.1.77:11434']);
    expect(lab.seen.single.authorization, isNull);
  });

  test('another path keeps them, with a new model', () async {
    await seedAiServer(lab.store);
    await open();
    final before = model();
    await controller().saveServer('$homeOrigin/api/v1');
    expect((setup().hasToken, setup().hasConsent), (true, true));
    expect(model(), isNot(same(before)));
    expect(model()!.name, 'gemma4:12b');
    await expectLater(ask(before!), _fails(AiServerFailure.cancelled));
    expect(lab.connected, isEmpty);
  });

  group('ends what is running and what was handed out:', () {
    final changes = <String, Future<void> Function(AiServerController)>{
      'another address': (c) => c.saveServer(_otherAddress),
      'another token': (c) => c.saveServer(homeAddress, token: 'another'),
      'no token': (c) => c.removeToken(),
      'another model': (c) => c.chooseModel('qwen3.5:4b'),
      'another context size': (c) => c.chooseContextTokens(8192),
      'no consent': (c) => c.withdrawConsent(),
      'removing it': (c) => c.remove(),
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
    await controller().saveServer(homeAddress);
    await controller().chooseModel('gemma4:12b');
    await controller().chooseContextTokens(defaultContextTokens);
    await expectLater(
      controller().saveServer('http://8.8.8.8/v1'),
      _fails(AiServerFailure.needsHttps),
    );
    await expectLater(
      controller().saveServer(_otherAddress, token: 'with a space'),
      _fails(AiServerFailure.invalidToken),
    );
    expect(setup().address!.origin, homeOrigin);
    lab.hold!.complete();
    lab.hold = null;
    expect((await answer).text, 'A summary.');
  });

  test('the list of models needs no consent and sends no text', () async {
    await open();
    await controller().saveServer(homeAddress, token: secretToken);
    expect(await controller().listModels(), ['gemma4:12b', 'qwen3.5:4b']);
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
    final models = controller().listModels();
    final stopped = expectLater(models, _fails(AiServerFailure.cancelled));
    while (lab.seen.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await controller().remove();
    await stopped;
    expect(lab.store.items, isEmpty);
    expect(setup().address, isNull);
  });

  test('changes that overlap end with the last one', () async {
    await open();
    final c = controller();
    await Future.wait([
      c.saveServer(homeAddress, token: secretToken),
      c.chooseModel('gemma4:12b'),
      c.giveConsent(AiServerAddress.parse(homeAddress)),
      c.remove(),
    ]);
    expect(lab.store.items, isEmpty);
    expect(model(), isNull);
  });

  test('a withdrawal counts even when it cannot be written', () async {
    await seedAiServer(lab.store);
    await open();
    lab.store.failNext(
      SecureStoreOperation.delete,
      SecureStoreFailure.unavailable,
    );
    await expectLater(
      controller().withdrawConsent(),
      throwsA(isA<SecureStoreException>()),
    );
    expect(model(), isNull);
    expect(setup().hasConsent, isFalse);
    await controller().giveConsent(setup().address!);
    expect(model(), isNotNull);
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
    lab.store.corrupt('golpo.ai-server.token');
    expect((await open()).hasToken, isFalse);
    await controller().saveServer(homeAddress, token: 'new-token');
    expect(setup().hasToken, isTrue);
  });

  test('a context size that is none of the choices is the default', () async {
    await seedAiServer(lab.store);
    for (final odd in ['', '-1', '99999999999', 'many']) {
      lab.store.seed('golpo.ai-server.context', odd);
      expect((await open()).contextTokens, defaultContextTokens, reason: odd);
    }
  });
}
