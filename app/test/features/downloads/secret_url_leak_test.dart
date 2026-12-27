// No app output of a download shows its link's query (add-librivox-debrid
// task 2.7, design D10; downloads delta "Token absent everywhere").
//
// The device is real where a leak could pass: `SecretLeakLab` runs a real
// QuickJS plugin whose `getDownload` builds TorBox-style links carrying two
// sentinels as `token=` and `key=`, logs them (as text and in fields), and
// throws errors that hold them, through the real gateway, the real log store
// (a database file) and the real export text. The accepted descriptors go
// to a real `DownloadManager` on the same database file, whose engine is
// the app's real Android or iOS engine Dart side over a fake platform
// channel that answers each flow as the native engine does: success, a 403,
// a refused redirect, a failure, a channel error and a failure detail
// holding the link (the last two are not what the native engines send:
// they prove the Dart side cleans what the platform says). Then the real
// `ManagerDownloadsController` lists the store for the real Downloads tab,
// and the real backup exporter writes a backup.
//
// Two halves. "Registered": the keys come from `host.settings.secret`, so
// the host knows them (redaction by value) and the gateway marks the file
// (narrowed allowlist). "Not registered": the plugin makes the same links
// from values the host never saw: what the engines and screens print then
// depends on their own rules alone (and the log on its `token=` pattern
// rule). A plugin logging an unregistered value bare, with no `name=`, is
// the plugin's own leak and not provable here.
//
// Searched: every `debugPrint` line, the gateway's results and errors, the
// descriptors and engine events as text, the Downloads tab's texts and
// semantics labels, the stored activity log, its export text, and every
// byte of every file of the device (the database file included) and of each
// compressed backup entry, for each sentinel as typed, percent- and
// form-encoded, base64(url) at three alignments and hex.
//
// Controls: the platform channel's `start` arguments (where the link must
// go) hold each sentinel, and the scan finds them there; and in a
// Downloads row whose title is made to hold the link.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/manager_downloads_controller.dart';
import 'package:golpo/features/plugins/log/plugin_log_text.dart';
import 'package:golpo/platform/downloads/android_transfer_engine.dart';
import 'package:golpo/platform/downloads/ios_transfer_engine.dart';
import 'package:golpo/platform/downloads/native_transfer_engine.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/downloads_harness.dart';

/// An unregistered sentinel (the feature file's).
const _plainA = 'SENTINEL-7f3a';

/// An unregistered sentinel that a URL, a form and base64 write differently.
const _plainB = 'SENTINEL 7f/3a+b=c&d?e';

final _scan = SecretScan(const [leakKeyA, leakKeyB, _plainA, _plainB]);

const _cdn = 'nexus-1.weur.tb-cdn.st';
const _network = [leakHost, 'archive.org', '*.weur.tb-cdn.st'];

/// The flows; the file name of each link is the flow's name.
const _flows = [
  'success',
  'forbidden',
  'refusedRedirect',
  'failure',
  'channelError',
  'nativeDetail',
];

/// `getDownload('<reg|plain>-<flow>')`. The plain sentinels are joined at
/// run time, so the bundle file holds neither (it is on the device too).
const _plugin = r'''
async function getDownload(id) {
  var parts = id.split('-');
  var reg = parts[0] === 'reg';
  var flow = parts[1];
  var a, b;
  if (reg) {
    a = await host.settings.secret('torboxApiKey');
    b = await host.settings.secret('premiumizeApiKey');
  } else {
    a = ['SENTINEL', '7f3a'].join('-');
    b = ['SENTINEL', '7f/3a+b=c&d?e'].join(' ');
  }
  var url = 'https://nexus-1.weur.tb-cdn.st/dl/' + flow + '.mp3?token=' +
    encodeURIComponent(a) + '&key=' + encodeURIComponent(b) + '&file_id=1';
  host.log.info('TorBox link ready: ' + url);
  host.log.warn('requestdl answered', { data: url, links: [url] });
  if (reg) host.log.info('with keys ' + a + ' and ' + b);
  if (flow === 'reported') throw host.PluginError('network', 'TorBox link failed: ' + url);
  if (flow === 'thrown') throw new Error('could not fetch ' + url);
  return { files: [{ url: url, sizeBytes: 1000, mimeType: 'audio/mpeg' }] };
}
async function search(q, page) { return { items: [] }; }
async function getDetails(id) { return null; }
''';

final class _PassingFinisher implements FileFinisher {
  @override
  Future<FileStepResult> verify(DownloadEntry e, DownloadFileEntry f) async =>
      const FileStepPassed();

  @override
  Future<FileStepResult> decrypt(DownloadEntry e, DownloadFileEntry f) async =>
      const FileStepPassed();

  @override
  void abandon(String entryId, int ordinal) {}
}

final class _NoHandoff implements HandoffHandler {
  @override
  Future<void> handOff(HandoffRequest request) async {}
}

final class _NoRemover implements DownloadFileRemover {
  @override
  Future<void> deleteFile(String path) async {}

  @override
  Future<void> deleteDirectory(String path) async {}
}

/// One platform: its engine, channel and downloads root.
typedef _Platform = ({
  String name,
  String channel,
  String root,
  ChannelTransferEngine Function(DownloadPaths, Stream<Object?>) build,
});

final _platforms = <_Platform>[
  (
    name: 'Android',
    channel: androidDownloadsChannelName,
    root: '/data/user/0/me.nafiulis.golpo/files/Downloads',
    build: (paths, events) => AndroidTransferEngine(
      paths: paths,
      unmeteredOnly: (_) async => false,
      askNotificationPermission: () async {},
      platformEvents: events,
    ),
  ),
  (
    name: 'iOS',
    channel: nativeDownloadsChannelName,
    root:
        '/var/mobile/Containers/Data/Application/'
        '0A1B2C3D-0000-4000-8000-000000000001/Library/Application Support/'
        'Downloads',
    build: (paths, events) => IosTransferEngine(
      paths: paths,
      unmeteredOnly: (_) async => false,
      platformEvents: events,
    ),
  ),
];

/// What the native engine answers for the flow named in [url]'s path, with
/// the fixed details it sends (`RangeTransfer.kt`, `ResponseRules.swift`).
Map<String, Object?>? _answer(String id, String url) {
  final flow = Uri.parse(url).pathSegments.last.split('.').first;
  return switch (flow) {
    'success' => {'id': id, 'type': 'completed', 'bytes': 1000},
    'forbidden' => {
      'id': id,
      'type': 'failed',
      'kind': 'linkRejected',
      'detail': 'HTTP 403',
    },
    'refusedRedirect' => {
      'id': id,
      'type': 'failed',
      'kind': 'unsafeLink',
      'detail': "a host not on the plugin's allowlist",
    },
    'failure' => {
      'id': id,
      'type': 'failed',
      'kind': 'network',
      'detail': 'connection failed (IOException)',
    },
    // A detail that holds the link (the native engines send fixed texts;
    // the Dart side must not print one that does not).
    'nativeDetail' => {
      'id': id,
      'type': 'failed',
      'kind': 'server',
      'detail':
          'HTTP 500 from $url (token=${Uri.parse(url).queryParameters['token']})',
    },
    _ => null,
  };
}

/// Every text the screen holds: Text, RichText, semantics.
Future<List<String>> _screenTexts(WidgetTester tester) async {
  final out = <String>[];
  for (final w in tester.widgetList<Text>(find.byType(Text))) {
    out.add(w.data ?? w.textSpan?.toPlainText() ?? '');
  }
  for (final w in tester.widgetList<RichText>(find.byType(RichText))) {
    out.add(w.text.toPlainText());
  }
  final handle = tester.ensureSemantics();
  await tester.pump();
  for (final node in find.semantics.byPredicate((_) => true).evaluate()) {
    out.addAll([node.label, node.value, node.hint, node.tooltip]);
  }
  handle.dispose();
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final platform in _platforms) {
    testWidgets('${platform.name}: registered and unregistered links leave '
        'no sentinel in a log line, the activity log, its export, the '
        'Downloads tab or a backup', (tester) async {
      final printed = <String>[];
      final previous = debugPrint;
      debugPrint = (message, {wrapWidth}) => printed.add(message ?? '');
      addTearDown(() => debugPrint = previous);

      // The lab's fetch goes to its own loopback server.
      HttpOverrides.global = null;
      final lab = (await tester.runAsync(
        () => SecretLeakLab.create(
          source: _plugin,
          capabilities: const {PluginCapability.source},
          network: _network,
        ),
      ))!;
      addTearDown(() => tester.runAsync(lab.dispose));

      // The fake platform side of the engine.
      final calls = <MethodCall>[];
      final events = StreamController<Object?>.broadcast();
      addTearDown(events.close);
      final channel = MethodChannel(platform.channel);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call);
        if (call.method != 'start') return null;
        final args = call.arguments as Map;
        final answer = _answer(args['id']! as String, args['url']! as String);
        if (answer == null) {
          // A channel error whose message and details hold the link.
          throw PlatformException(
            code: 'failed',
            message: 'IOException for ${args['url']}',
            details: args['url'],
          );
        }
        scheduleMicrotask(() => events.add(answer));
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );

      final texts = <String>[];
      late List<DownloadItem> items;
      late Map<String, (DownloadEntryState, String?)> outcomes;
      await tester.runAsync(() async {
        await lab.setKeys();
        final paths = DownloadPaths(platform.root);
        final native = platform.build(paths, events.stream);
        // As the composition wraps it: each transfer leaves an entry in the
        // activity log, also in detail.
        await lab.logs.detail.turnOn(leakPluginId);
        final engine = LoggedTransferEngine(native, lab.requests);
        engine.events.listen(
          (e) => texts.add('event $e ${e is TransferFailed ? e.detail : ''}'),
        );
        final clock = FakeClock(DateTime.utc(2026, 12, 24));
        final store = DriftDownloadStore(lab.db, clock: clock);
        var ids = 0;
        final manager = DownloadManager(
          store: store,
          engine: engine,
          clock: clock,
          paths: paths,
          finisher: _PassingFinisher(),
          handoff: HandoffRegistry()
            ..register(DownloadKind.audiobook, _NoHandoff()),
          allowlistFor: (_) => DomainAllowlist.parse(_network),
          fileRemover: _NoRemover(),
          idGenerator: () => 'leak-${++ids}',
        );
        final titles = <String, String>{};
        for (final half in ['reg', 'plain']) {
          for (final flow in [..._flows, 'reported', 'thrown']) {
            final result = await lab.gateway.getDownload(
              leakPluginId,
              '$half-$flow',
            );
            texts.add('gateway $result ${result.errorOrNull?.message}');
            if (result is! GatewaySuccess<DownloadDescriptor>) continue;
            final descriptor = result.value;
            texts.add('descriptor $descriptor ${descriptor.files.single}');
            expect(descriptor.files.single.secretBearing, half == 'reg');
            final title = 'Beacon $half $flow';
            final outcome = await manager.enqueue(
              DownloadRequest(
                pluginId: leakPluginId,
                itemId: '$half-$flow',
                title: title,
                kind: DownloadKind.audiobook,
                descriptor: descriptor,
              ),
            );
            texts.add('enqueue $outcome');
            titles[title] = (outcome as EnqueueAccepted).record.entry.id;
          }
        }
        // Each entry ends (finished or needs attention).
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        outcomes = {};
        while (DateTime.now().isBefore(deadline)) {
          await manager.idle;
          outcomes = {
            for (final MapEntry(key: title, value: id) in titles.entries)
              title: (
                (await store.find(id))!.entry.state,
                (await store.find(id))!.entry.stateReason,
              ),
          };
          if (outcomes.values.every(
            (o) =>
                o.$1 == DownloadEntryState.finished ||
                o.$1 == DownloadEntryState.needsAttention,
          )) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        final controller = ManagerDownloadsController(
          manager: manager,
          store: store,
          clock: clock,
          openBook: (_) {},
        );
        items = await controller.snapshot();
        controller.dispose();
        await manager.dispose();
        await native.close();
        await engine.close();
        await lab.flushLogs();
      });

      // The flows did what they say, on both halves.
      for (final half in ['reg', 'plain']) {
        expect(
          outcomes['Beacon $half success']!.$1,
          DownloadEntryState.finished,
        );
        expect(outcomes['Beacon $half refusedRedirect'], (
          DownloadEntryState.needsAttention,
          'unsafe-link',
        ));
        for (final flow in [
          'forbidden',
          'failure',
          'channelError',
          'nativeDetail',
        ]) {
          expect(
            outcomes['Beacon $half $flow']!.$1,
            DownloadEntryState.needsAttention,
            reason: flow,
          );
        }
      }
      expect(items, hasLength(12));

      // Control: the link went to the platform, and the scan sees it there.
      final starts = [
        for (final c in calls)
          if (c.method == 'start') jsonEncode(c.arguments),
      ];
      expect(starts, hasLength(12));
      final atChannel = _scan.findInText(starts.join('\n'));
      for (final s in [leakKeyA, leakKeyB, _plainA, _plainB]) {
        expect(atChannel.where((h) => h.startsWith('$s/')), isNotEmpty);
      }

      // Engine lines, gateway answers, events.
      expect(printed.where((l) => l.startsWith('GolpoTransfer')), isNotEmpty);
      for (final line in [...printed, ...texts]) {
        expect(_scan.findInText(line), isEmpty, reason: line);
        // A plugin's own error text may name a link (redacted); nothing
        // the host writes does.
        if (!line.startsWith('gateway ')) {
          expect(line, isNot(contains('/dl/')), reason: line);
        }
      }

      // The activity log and its export.
      final stored = (await tester.runAsync(
        () => lab.logs.export(leakPluginId),
      ))!;
      expect(stored.length, greaterThanOrEqualTo(14));
      final export = logExportText(leakPluginId, stored);
      expect(export, contains('TorBox link ready'));
      expect(export, contains(redactionMarker));
      expect(_scan.findInText(export), isEmpty, reason: export);
      for (final e in stored) {
        final row = '${e.message} ${e.fieldsJson} ${e.entryPoint}';
        expect(_scan.findInText(row), isEmpty, reason: row);
      }

      // Every transfer has its entry: host, extension and parameter names,
      // and never the path (not even of a link the host knows no secret of).
      final requests = [for (final e in stored) ?PluginRequestInfo.of(e)];
      expect(requests, hasLength(12));
      for (final r in requests) {
        expect(r.purpose, RequestPurpose.download);
        expect(r.url, 'https://$_cdn/….mp3');
        expect(r.params, 'file_id, key, token');
        expect(r.isDetailed, isFalse);
      }
      expect(
        [for (final r in requests.take(6)) (r.stage?.id, r.status)],
        [
          (null, null),
          ('reading', 403),
          ('refused', null),
          ('connect', null),
          ('refused', null),
          ('reading', 500),
        ],
      );
      for (final e in stored.where((e) => e.isRequest)) {
        final row = '${e.message} ${e.fieldsJson}';
        for (final piece in ['/dl/', 'token=', 'SENTINEL', 'TEST']) {
          expect(row, isNot(contains(piece)), reason: row);
        }
      }

      // The Downloads tab, every text and semantics label.
      downloadsScenario.controller.set(items);
      await openDownloadsTab(tester);
      final shown = <String>[];
      for (var i = 0; i < 6; i++) {
        shown.addAll(await _screenTexts(tester));
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
        await tester.pumpAndSettle();
      }
      expect(shown.join('\n'), contains('Beacon reg refusedRedirect'));
      for (final text in shown) {
        expect(_scan.findInText(text), isEmpty, reason: text);
      }

      // A backup made afterwards, and every file of the device.
      final hits = (await tester.runAsync(() async {
        await lab.exportBackup();
        await lab.close();
        return _scan.findInFiles(lab.dir);
      }))!;
      expect(hits, isEmpty);
    });
  }

  testWidgets('control: a Downloads row made to hold the link is caught in '
      'its texts and labels', (tester) async {
    final link =
        'https://$_cdn/dl/x.mp3?token=$_plainA&key='
        '${Uri.encodeQueryComponent(_plainB)}';
    final s = downloadsScenario;
    s.controller.set([s.item('Beacon $link')]);
    await openDownloadsTab(tester);
    final hits = _scan.findInText((await _screenTexts(tester)).join('\n'));
    expect(hits, containsAll(['$_plainA/raw', '$_plainB/form']));
  });
}
