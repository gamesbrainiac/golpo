// Device journey: the Android background download engine takes a transfer,
// runs it as WorkManager work and reports back (bootstrap-foundation task
// 7.21). The test copy of the app only (`make e2e-android`): there is no
// WorkManager on the host, where `make test` never runs this file.
//
// Real on the device: the app's `AndroidTransferEngine`, its platform channel,
// the encrypted request store (Android Keystore), WorkManager with its network
// constraint, the `dataSync` foreground service and its notification, the
// name lookup, the retries and the events back to Dart. The device needs some
// network connection, or WorkManager rightly holds the work back.
//
// NOT covered: a transfer that moves bytes. The engine accepts only HTTPS on
// port 443 of a name the system resolver knows, at a public address or, in a
// development build, at one private address; nothing on a phone can listen on
// port 443, and the name of the Mac's mock store does not resolve on a tablet
// unless its Wi-Fi DNS setting is changed. So the transfer here is one that
// must fail: a name under `.test`, reserved for tests, which the public name
// system never answers (`.invalid` is refused before the engine starts).
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_composition.dart'
    show downloadsDirectoryName;
import 'package:golpo/platform/downloads/android_transfer_engine.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo_core/golpo_core.dart';

void main() {
  testWidgets('the background engine runs a transfer, reports its failure '
      'and forgets a cancelled one', (tester) async {
    await tester.runAsync(() async {
      // Part files must be where the native side expects them.
      final root = await AppStorageRoot.resolve();
      final paths = DownloadPaths('${root.path}/$downloadsDirectoryName');
      final engine = AndroidTransferEngine(
        paths: paths,
        unmeteredOnly: (_) async => false,
        titleOf: (_) async => 'Device test',
      );
      addTearDown(engine.close);

      TransferRequest request(String entry) {
        final part = paths.partFile(entry, 0);
        File(part).parent.createSync(recursive: true);
        return TransferRequest(
          entryId: entry,
          ordinal: 0,
          url: Uri.parse('https://device-test.golpo.test/book.mp3'),
          partFile: part,
          expectedBytes: 1000,
          allowlist: DomainAllowlist.parse(const ['device-test.golpo.test']),
        );
      }

      Future<Set<String>> known() async => {
        for (final t in await engine.recoveredTransfers()) t.id,
      };

      // One that runs until the engine gives it up.
      final failing = request('e2e-fails');
      final ended = engine.events
          .firstWhere((e) => e.id == failing.id && e is! TransferProgress)
          .timeout(const Duration(seconds: 150));
      await engine.start(failing);
      final event = await ended;
      expect(event, isA<TransferFailed>());
      expect(
        (event as TransferFailed).kind,
        TransferFailureKind.network,
        reason: event.detail,
      );
      expect(event.detail, contains('name lookup failed'));
      expect(await known(), isNot(contains(failing.id)));

      // One that is cancelled while the engine holds it.
      final cancelled = request('e2e-cancelled');
      final late = <TransferEvent>[];
      final sub = engine.events
          .where((e) => e.id == cancelled.id)
          .listen(late.add);
      addTearDown(sub.cancel);
      await engine.start(cancelled);
      // Long enough for the worker to run and to fail its first name lookup.
      // Not asked with recoveredTransfers: that question stops every
      // transfer (SRD-346), so nothing would be left to cancel.
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(late, isEmpty, reason: 'it is still running');
      await engine.cancel(cancelled.id);
      await Future<void>.delayed(const Duration(seconds: 2));
      // The engine may need longer than that on a busy phone: wait for it, and
      // say what never happened.
      final watch = Stopwatch()..start();
      while ((await known()).contains(cancelled.id)) {
        if (watch.elapsed > const Duration(seconds: 15)) {
          fail('gave up waiting: the cancelled transfer to leave the engine');
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      expect(await known(), isNot(contains(cancelled.id)));
      expect(late, isEmpty, reason: 'no event follows a cancel');
    });
  });
}
