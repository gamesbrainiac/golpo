/// Address, token, consent, model and context size are in no backup, no log
/// and no error (add-book-summaries D3, D4 and D17).
@Tags(['security'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/features/settings/backup/backup_gateway.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart' show SecretScan;

import '../../../support/ai_server_harness.dart';
import '../../../support/library_harness.dart';

/// Not the example of the messages, which may name theirs.
const _address = 'http://10.98.76.54:11434/v1';
const _model = 'model-of-the-user:12b';
const _context = 131072;

/// The consent holds the origin, so the host finds it as well as the address.
final _scan = SecretScan([secretToken, '10.98.76.54', _model, '$_context']);

void main() {
  late AiServerLab lab;
  late ProviderContainer container;
  late Directory dir;

  setUp(() async {
    lab = await AiServerLab.start();
    final library = testLibrary;
    await library.ready;
    await library.addBook('Dune');
    dir = Directory.systemTemp.createTempSync('golpo-ai-server-');
    addTearDown(() => dir.deleteSync(recursive: true));
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        ...lab.overridesWithLibrary,
        storageRootProvider.overrideWithValue(
          AsyncData(FixedStorageRoot(dir.path)),
        ),
        libraryDatabaseProvider.overrideWith((ref) async => library.db),
        appInfoProvider.overrideWithValue(
          const AppInfo(version: '1.2.3', buildNumber: '4'),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(libraryDatabaseProvider.future);
  });

  Future<void> setUpServer() async {
    final controller = container.read(aiServerProvider.notifier);
    final id = await controller.saveServer(null, _address, token: secretToken);
    await controller.chooseModel(id, _model);
    await controller.chooseContextTokens(id, _context);
    await controller.giveConsent(id, AiServerAddress.parse(_address));
    expect(container.read(summaryModelProvider), isNotNull);
    expect(lab.store.items, hasLength(6));
  }

  Future<List<String>> exportAndScan() async {
    final result = await container.read(backupGatewayProvider).export(dir.path);
    expect(result, isA<BackupExported>());
    return _scan.findInFiles(dir);
  }

  test('a real backup holds none of the five', () async {
    await setUpServer();
    expect(await exportAndScan(), isEmpty);
  });

  test('the scan sees each of them when it is there', () async {
    final settings = DriftSettingsStore(testLibrary.db);
    for (final (i, value) in [
      _address,
      secretToken,
      _model,
      '$_context',
    ].indexed) {
      await settings.setString('control.$i', value);
    }
    final hits = (await exportAndScan()).join('\n');
    for (final value in _scan.forms.keys) {
      expect(hits, contains(value));
    }
  });

  test('no log and no error quotes one', () async {
    final said = <String>[];
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) => said.add('$message');
    addTearDown(() => debugPrint = print);

    Future<void> failing(Future<Object?> Function() body) async {
      try {
        await body();
        fail('it should have failed');
      } on Exception catch (error, trace) {
        said.addAll(['$error', '$trace', aiServerErrorText(error)]);
      }
    }

    await runZoned(
      () async {
        await setUpServer();
        final controller = container.read(aiServerProvider.notifier);
        final id = container.read(aiServerProvider).value!.inUse!.id;
        Future<Object?> ask() => container
            .read(summaryModelProvider)!
            .answer(instruction: 'i', text: 't');
        // The server repeats what it was sent, in every kind of answer.
        lab.answer = '$secretToken $_address $_model $_context';
        for (final status in [200, 302, 401, 404, 500]) {
          lab.status = status;
          await failing(() => controller.listModels(id));
          await failing(ask);
        }
        lab.down = true;
        await failing(() => controller.listModels(id));
        await failing(ask);
        await failing(() => controller.saveServer(id, '$_address?a=1'));
        await failing(
          () => controller.saveServer(id, _address, token: '$secretToken x'),
        );
        for (final failure in SecureStoreFailure.values) {
          lab.store.failNext(SecureStoreOperation.write, failure);
          await failing(() => controller.chooseModel(id, '$_model-$failure'));
        }
        said.addAll([
          '${container.read(aiServerProvider)}',
          '${container.read(aiServerProvider).value}',
          '${container.read(aiServerProvider).value!.sources}',
          '${await (await container.read(aiServerRecordProvider.future)).read()}',
          '${container.read(summaryModelProvider)}',
          '$controller',
        ]);
      },
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => said.add(line),
      ),
    );
    expect(said.length, greaterThan(40));
    expect(_scan.findInText(said.join('\n')), isEmpty);
  });
}
