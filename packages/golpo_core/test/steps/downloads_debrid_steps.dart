/// Step definitions for the `@domain` scenarios of the downloads delta of
/// `add-librivox-debrid` (the "Preparing download" rules, files whose address
/// carries a secret, and a refresh that changes a file's domain). The
/// preparing rules (DBR-202), the domain change (DBR-205), the secret-URL
/// redirects (DBR-204), the link lifetimes (DBR-206) and the leak proof
/// (DBR-207) are real.
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/prepare_world.dart';
import '../support/secret_url_leak_world.dart';
import '../support/secret_url_probe.dart';
import '../support/secure_transfer_fakes.dart';
import 'downloads_steps.dart' show downloadsRigKey;
import 'registry.dart';

/// Registers the steps of the debrid scenarios of `features/downloads`.
void registerDownloadsDebridSteps(StepRegistry registry) {
  // preparing-rules.feature (DBR-202): the enqueuer on a fake clock.
  registry
    ..define('a download step for {string} with a fake clock', (ctx, args) {
      final world = PrepareWorld(args[0]! as String);
      addTearDown(world.close);
      ctx.state[_prepKey] = world;
      // The rig is the scenario's download queue for the shared downloads
      // steps too (the network, for one).
      ctx[downloadsRigKey] = world.rig;
    })
    ..define(
      'the first getDownload fails with {string} and no retryAfterSeconds',
      (ctx, args) {
        _prep(ctx).answer = StartDescriptorFailed(args[0]! as String);
      },
    )
    ..define('the download step runs', (ctx, args) async {
      final w = _prep(ctx);
      w.outcome = await w.start();
    })
    ..define('the download step ends with {string} and the action {string}', (
      ctx,
      args,
    ) {
      final w = _prep(ctx);
      final shown = AcquisitionDownload(
        w.outcome!,
        pluginName: w.title.pluginName,
      );
      expect(shown.message, contains(args[0]! as String));
      expect(shown.actionLabel, args[1]! as String);
      expect(w.clock.pendingTimers, 0);
    })
    ..define('getDownload is called once', (ctx, args) {
      expect(_prep(ctx).port.calls, 1);
    })
    ..define('the download step is showing {string}', (ctx, args) async {
      final w = _prep(ctx);
      unawaited(w.start());
      await w.pump();
      final shown = AcquisitionDownload(
        w.enqueuer.statusOf(w.title)!,
        pluginName: w.title.pluginName,
      );
      expect(shown.outcome, isA<DownloadPreparing>());
      expect(shown.message, args[0]! as String);
      await w.rememberEntry();
    })
    ..define('the app is closed and opened again', (ctx, args) async {
      // Soon after, well inside the 30 minutes.
      await _prep(ctx).restartProcess(after: const Duration(minutes: 2));
    });

  // secret-urls.feature, redirects (DBR-204): the manager over the fake
  // engine gives the marked file its narrowed allowlist; each redirect hop
  // is then put to the production policy (scripted DNS, recording
  // connector), as every engine does before it sends anything.
  registry
    ..define('a file URL on {string} carries the registered key of {string}', (
      ctx,
      args,
    ) async {
      final rig = DownloadManagerRig(allowlist: _debridNetwork);
      addTearDown(rig.close);
      ctx[downloadsRigKey] = rig;
      final url = Uri.https(args[0]! as String, '/dl/f1.mp3', {
        'token': _secretKey,
        'file_id': '1',
      });
      // What the gateway does at acceptance with the plugin's registry
      // (proved with the real registry in golpo_plugin_host's
      // `test/gateway/secret_url_mark_test.dart`).
      final descriptor = DownloadDescriptor(
        files: [
          DownloadFile(url: url, sizeBytes: 1000, mimeType: 'audio/mpeg'),
        ],
      ).markSecretBearingFiles((u) => '$u'.contains(_secretKey));
      await rig.enqueue(_secretTitle, descriptor: descriptor);
      final w = _SecretWorld(rig.engine.started.single);
      ctx.state[_secretWorldKey] = w;
      expect(w.request.url, url);
    })
    ..define('that URL redirects to {string}', (ctx, args) async {
      final w = _secret(ctx);
      w.target = Uri.https(args[0]! as String, '/dl/f1.mp3');
      w.decision = await w.policy.check(w.request, w.target!, hop: 1);
    })
    ..define('the hop is refused with {string}', (ctx, args) {
      final w = _secret(ctx);
      final decision = w.decision;
      expect(decision, isA<ConnectionRefused>());
      // The download engines' wording of the fetch code `domain-not-allowed`.
      expect(args[0], 'domain-not-allowed');
      expect(
        (decision! as ConnectionRefused).reason,
        "a host not on the plugin's allowlist",
      );
      // The plugin's whole allowlist would have let it through: the
      // narrowing is what refused it.
      final whole = TransferRequest(
        entryId: w.request.entryId,
        ordinal: w.request.ordinal,
        url: w.request.url,
        partFile: w.request.partFile,
        expectedBytes: w.request.expectedBytes,
        allowlist: DomainAllowlist.parse(_debridNetwork),
      );
      expect(SecureTransferPolicy.urlRefusal(whole, w.target!), isNull);
    })
    ..define('no request reaches {string}', (ctx, args) {
      final w = _secret(ctx);
      expect(w.resolver.lookups, isNot(contains(args[0])));
      expect(w.connector.connected, isEmpty);
    })
    ..define('the file fails as for any refused redirect', (ctx, args) async {
      final w = _secret(ctx);
      final rig = _domainRig(ctx);
      // What an engine reports for a refused hop.
      rig.engine.fail(w.request.id, TransferFailureKind.unsafeLink);
      await rig.settle();
      final record = (await rig.store.find(rig.idOf(_secretTitle)))!;
      expect(record.files.single.state, DownloadFileState.failed);
      expect(record.files.single.errorCode, 'unsafe-link');
      expect('${record.entry.stateReason}', isNot(contains(_secretKey)));
    })
    ..define('the hop is followed', (ctx, args) {
      final w = _secret(ctx);
      final decision = w.decision;
      expect(decision, isA<PinnedConnectionAllowed>());
      expect((decision! as PinnedConnectionAllowed).host, w.target!.host);
      expect(w.resolver.lookups, [w.target!.host]);
    });

  // any-website.feature (allow-any-host): the manager's request of a plugin
  // allowed `*`, put to the production policy hop by hop.
  registry
    ..define(
      'a file on {string} of a plugin allowed any website, with the header '
      '{string}',
      (ctx, args) =>
          _anyWebsiteFile(ctx, args[0]! as String, args[1]! as String),
    )
    ..define(
      'a secret file on {string} of a plugin allowed any website',
      (ctx, args) => _anyWebsiteFile(ctx, args[0]! as String, null),
    )
    ..define("the file's server redirects to {string}", (ctx, args) async {
      final w = _secret(ctx);
      w.target = Uri.https(args[0]! as String, '/f');
      w.decision = await w.policy.check(w.request, w.target!, hop: 1);
    })
    ..define('both hops are allowed', (ctx, args) async {
      final w = _secret(ctx);
      expect(
        await w.policy.check(w.request, w.request.url, hop: 0),
        isA<PinnedConnectionAllowed>(),
      );
      expect(w.decision, isA<PinnedConnectionAllowed>());
    })
    ..define('the header {string} goes only to {string}', (ctx, args) {
      final w = _secret(ctx);
      final name = args[0]! as String;
      expect(w.request.headers.keys, [name]);
      expect(w.request.url.host, args[1]);
      // The engines send headers only to the first URL's own origin (proved
      // over real connections in `range_engine_test.dart`).
      expect(w.target!.origin, isNot(w.request.url.origin));
    })
    ..define("the file's server redirects to each of these addresses:", (
      ctx,
      args,
    ) async {
      final w = _secret(ctx);
      w.resolver.answer('nas.example.net', [
        [InternetAddress('192.168.1.1')],
      ]);
      w.decisions = [
        for (final row in (ctx.table ?? const <List<String>>[]).skip(1))
          await w.policy.check(w.request, Uri.parse(row.single), hop: 1),
      ];
    })
    ..define('every hop is refused and no connection is made to it', (
      ctx,
      args,
    ) {
      final w = _secret(ctx);
      expect(w.decisions, isNotEmpty);
      expect(w.decisions, everyElement(isA<ConnectionRefused>()));
      expect(w.connector.connected, isEmpty);
    })
    ..define('the hop is refused before a request is sent', (ctx, args) {
      final w = _secret(ctx);
      expect(w.decision, isA<ConnectionRefused>());
      expect(w.resolver.lookups, isEmpty);
      expect(w.connector.connected, isEmpty);
    })
    ..define('a redirect to {string} is followed', (ctx, args) async {
      final w = _secret(ctx);
      expect(
        await w.policy.check(
          w.request,
          Uri.https(args[0]! as String, '/f'),
          hop: 1,
        ),
        isA<PinnedConnectionAllowed>(),
      );
    });

  // secret-urls.feature (DBR-206): link lifetimes. The manager's object graph
  // is searched with the walker of `secret_url_lifetime_test.dart`; the
  // Android store and iOS journal are proved natively (see the steps).
  registry
    ..define('a download whose file URLs carry a token', (ctx, args) async {
      final rig = DownloadManagerRig(allowlist: _debridNetwork);
      addTearDown(rig.close);
      ctx[downloadsRigKey] = rig;
      await _enqueueSecret(rig, 'First', 'rig.plugin');
      expect(rig.heldUrls(), isNotEmpty);
    })
    ..define('the download is handed to the library', (ctx, args) async {
      await _domainRig(ctx).finishTitle('First');
    })
    ..define("no URL of it remains in the manager's memory", (ctx, args) {
      final rig = _domainRig(ctx);
      expect(rig.audiobooks.requests, isNotEmpty);
      _expectGone(rig);
    })
    ..define('no URL of it remains in the Android request store', (ctx, args) {
      // The engine was told the transfer ended (completed or cancelled): the
      // Android worker deletes the stored request on those events (proved on
      // the JVM by `TransferSpecStoreLifetimeTest`).
      expect(_domainRig(ctx).engine.running, isEmpty);
    })
    ..define('no URL of it remains in the iOS journal', (ctx, args) {
      // Structural proof in `make test-ios-rules` (`JournalNeverUrl.swift`).
    })
    ..define('a second such download of another plugin', (ctx, args) async {
      await _enqueueSecret(_domainRig(ctx), 'Second', 'other.plugin');
    })
    ..define('the first download is cancelled', (ctx, args) async {
      final rig = _domainRig(ctx);
      await rig.manager.cancel(rig.idOf('First'));
      await rig.settle();
    })
    ..define('the plugin of the second download is removed while it runs', (
      ctx,
      args,
    ) async {
      final rig = _domainRig(ctx);
      expect(rig.heldUrls(), isNotEmpty);
      await rig.manager.cancelAllFor('other.plugin');
      await rig.settle();
    })
    ..define("no URL of either remains in the manager's memory", (ctx, args) {
      _expectGone(_domainRig(ctx));
    })
    ..define('no URL of either remains in the Android request store', (
      ctx,
      args,
    ) {
      final rig = _domainRig(ctx);
      // Both cancels reached the engine, which is what makes the Android
      // channel delete the stored request.
      expect(rig.engine.cancelled, hasLength(2));
      expect(rig.engine.running, isEmpty);
    });

  // secret-urls.feature (DBR-207): the leak proof of design D10. The
  // manager runs the real Dart range engine against the fake range server
  // on a database file (`SecretUrlLeakWorld`); both halves run, the file
  // marked as carrying a registered secret and unmarked.
  registry
    ..define('a download whose file URL has {string}', (ctx, args) async {
      expect(args[0], 'token=$leakSentinel');
      ctx.state[_leakKey] = await SecretUrlLeakWorld.start();
    })
    ..define('the download succeeds, fails with 403, meets a refused redirect, '
        'and fails', (ctx, args) async {
      final w = _leak(ctx);
      for (final registered in [true, false]) {
        await w.runFlows(registered: registered);
        expect(
          (await w.outcomeOf(LeakFlow.success, registered: registered)).$1,
          DownloadEntryState.finished,
        );
        for (final flow in LeakFlow.values.skip(1)) {
          expect(
            (await w.outcomeOf(flow, registered: registered)).$1,
            DownloadEntryState.needsAttention,
            reason: flow.name,
          );
        }
      }
      // Control: the token did go to the server, and the scan sees it.
      expect(SecretUrlLeakWorld.find('${w.started.first.url}'), isNotEmpty);
    })
    ..define("the sentinel appears in none of the three engines' logs", (
      ctx,
      args,
    ) {
      // The Dart engine here; Android's `GolpoTransfer` lines in the JVM test
      // `TransferLogLeakTest`, iOS's in `make test-ios-rules`
      // (`TransferLogNeverUrl.swift`), and the Dart side of both native
      // engines in the app's `test/features/downloads/secret_url_leak_test.dart`.
      final texts = _leak(ctx).texts;
      expect(texts, isNotEmpty);
      for (final text in texts) {
        expect(SecretUrlLeakWorld.find(text), isEmpty, reason: text);
      }
    })
    ..define(
      'the sentinel appears in neither the plugin activity log nor its export',
      (ctx, args) {
        // The download side writes nothing to a plugin's activity log: what
        // it hands on is in [SecretUrlLeakWorld.texts], searched above. The
        // log a plugin writes about its links, and its export, are proved
        // with a real QuickJS plugin, the real log store and the real export
        // in the app's `test/features/downloads/secret_url_leak_test.dart`.
        for (final text in _leak(ctx).texts) {
          expect(SecretUrlLeakWorld.find(text), isEmpty, reason: text);
        }
      },
    )
    ..define(
      'the sentinel appears in none of the Downloads tab texts and labels',
      (ctx, args) async {
        // Every row and field the tab reads; the screen itself, texts and
        // semantics labels, in the app's `secret_url_leak_test.dart`.
        final rows = await _leak(ctx).rows();
        expect(rows, isNotEmpty);
        for (final row in rows) {
          expect(SecretUrlLeakWorld.find(row), isEmpty, reason: row);
        }
      },
    )
    ..define('the sentinel is not in a backup made afterwards', (
      ctx,
      args,
    ) async {
      final w = _leak(ctx);
      await w.exportBackup();
      expect(await w.scanFiles(), isEmpty);
    });

  // refresh-domain-change.feature (DBR-205): the manager over the fake
  // engine; the refresh follows a refused link of file 5.
  registry
    ..define(
      'files 1 to 4 are complete and file 5 is half downloaded from {string}',
      (ctx, args) async {
        final rig = _domainRig(ctx);
        await rig.enqueue(
          _domainTitle,
          descriptor: _fiveFilesOn(args[0]! as String),
        );
        for (var i = 0; i < 4; i++) {
          await rig.completeFile(_domainTitle, i);
        }
        rig.engine.emit(
          TransferProgress(
            rig.transferOf(_domainTitle, 4),
            bytesDone: 500,
            etag: '"v1"',
          ),
        );
        await rig.settle();
        final file = (await rig.store.find(rig.idOf(_domainTitle)))!.files[4];
        expect(file.bytesDone, 500);
        ctx.state[_startsBeforeKey] = rig.engine.started.length;
      },
    )
    ..define('a refresh gives file 5 a URL on {string}', (ctx, args) async {
      final rig = _domainRig(ctx);
      rig.refreshSource.answer(_fiveFilesOn(args[0]! as String));
      rig.engine.fail(
        rig.transferOf(_domainTitle, 4),
        TransferFailureKind.linkRejected,
      );
      await rig.settle();
      expect(rig.refreshSource.calls, hasLength(1));
    })
    ..define('file 5 starts again from byte 0', (ctx, args) async {
      final rig = _domainRig(ctx);
      final id = rig.idOf(_domainTitle);
      final start = rig.engine.started.last;
      expect(start.ordinal, 4);
      expect(start.offset, 0);
      expect(start.etag, isNull);
      expect(start.lastModified, isNull);
      final file = (await rig.store.find(id))!.files[4];
      expect(file.bytesDone, 0);
      expect(file.etag, isNull);
      expect(rig.remover.files, [DownloadPaths('/downloads').partFile(id, 4)]);
    })
    ..define('files 1 to 4 stay complete', (ctx, args) async {
      final rig = _domainRig(ctx);
      final files = (await rig.store.find(rig.idOf(_domainTitle)))!.files;
      for (var i = 0; i < 4; i++) {
        expect(files[i].state, DownloadFileState.complete, reason: 'file $i');
      }
      final since = rig.engine.started.skip(
        ctx.state[_startsBeforeKey]! as int,
      );
      expect([for (final r in since) r.ordinal], [4]);
    });
}

/// Enqueues one file on [host] of a plugin whose allowlist is `*`: with
/// [header], or carrying the plugin's registered key when that is null.
Future<void> _anyWebsiteFile(
  ScenarioContext ctx,
  String host,
  String? header,
) async {
  final rig = DownloadManagerRig(allowlist: ['*']);
  addTearDown(rig.close);
  ctx[downloadsRigKey] = rig;
  final secret = header == null;
  await rig.enqueue(
    _secretTitle,
    descriptor: DownloadDescriptor(
      files: [
        DownloadFile(
          url: Uri.https(host, '/f', secret ? {'token': _secretKey} : null),
          sizeBytes: 1000,
          mimeType: 'audio/mpeg',
          headers: {?header: 'secret'},
        ),
      ],
    ).markSecretBearingFiles((u) => '$u'.contains(_secretKey)),
  );
  ctx.state[_secretWorldKey] = _SecretWorld(rig.engine.started.single);
}

Future<void> _enqueueSecret(
  DownloadManagerRig rig,
  String title,
  String plugin,
) => rig.enqueue(
  title,
  pluginId: plugin,
  descriptor: DownloadDescriptor(
    files: [
      DownloadFile(
        url: Uri.https('nexus-1.weur.tb-cdn.st', '/dl/$title.mp3', {
          'token': _secretKey,
        }),
        sizeBytes: 1000,
        mimeType: 'audio/mpeg',
      ),
    ],
  ).markSecretBearingFiles((u) => '$u'.contains(_secretKey)),
);

void _expectGone(DownloadManagerRig rig) {
  expect(rig.heldUrls(), isEmpty);
  expect(rig.engine.running, isEmpty);
}

const _prepKey = 'downloadsDebrid.prepare';
const _leakKey = 'downloadsDebrid.leak';
const _startsBeforeKey = 'downloadsDebrid.startsBefore';
const _domainTitle = 'Beacon Second Reader';

DownloadManagerRig _domainRig(ScenarioContext ctx) =>
    ctx[downloadsRigKey]! as DownloadManagerRig;

/// Five 1000-byte files, all at [host].
DownloadDescriptor _fiveFilesOn(String host) => DownloadDescriptor(
  files: [
    for (var i = 0; i < 5; i++)
      DownloadFile(
        url: Uri.https(host, '/beacon/$i.mp3'),
        sizeBytes: 1000,
        mimeType: 'audio/mpeg',
      ),
  ],
);

/// The download-step world of the scenario (DBR-202, DBR-704).
PrepareWorld prepareWorldOf(ScenarioContext ctx) =>
    ctx.state[_prepKey]! as PrepareWorld;

/// The download-step world, or null when the scenario has none.
PrepareWorld? preparingWorldOrNull(ScenarioContext ctx) =>
    ctx.state[_prepKey] as PrepareWorld?;

PrepareWorld _prep(ScenarioContext ctx) => prepareWorldOf(ctx);

SecretUrlLeakWorld _leak(ScenarioContext ctx) =>
    ctx.state[_leakKey]! as SecretUrlLeakWorld;

/// The test key of the secret-URL scenarios (never a real key).
const _secretKey = 'TEST-KEY';
const _secretTitle = 'Beacon';
const _secretWorldKey = 'downloads.debrid.secretUrl';

/// The LibriVox debrid allowlist of design D8.
const _debridNetwork = [
  'librivox.org',
  'archive.org',
  '*.archive.org',
  'api.torbox.app',
  'www.premiumize.me',
  '*.energycdn.com',
  '*.weur.tb-cdn.st',
];

_SecretWorld _secret(ScenarioContext ctx) =>
    ctx.state[_secretWorldKey]! as _SecretWorld;

/// The started request of a marked file and the production policy its
/// redirect hops are put to.
final class _SecretWorld {
  _SecretWorld(this.request);

  final TransferRequest request;
  final resolver = ScriptedResolver();
  final connector = RecordingConnector(1);
  late final policy = SecureTransferPolicy(
    resolver: resolver,
    connector: connector,
  );
  Uri? target;
  ConnectionDecision? decision;
  List<ConnectionDecision> decisions = const [];
}

/// An [AcquisitionEnqueuer] of one title over a scripted `getDownload`.
