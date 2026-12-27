// Plugin error text is redacted of the plugin's secrets (PLG-421; the
// finding of `sign_in_policy_test.dart`, "Secrets"): every path by which
// text a plugin controls leaves the sandbox as an error or a fault
// (`GatewayError.message`, the `PluginReportedError` and `PluginFault` a
// scheduler call fails with, `PluginFault.thrown`, `PluginFaultEvent`s,
// suspensions) and the plugin log written before a secret was registered.
//
// Real QuickJS worker isolates under the real [PluginScheduler] (its default
// runtime factory, given the registry) and [PluginGateway]; a small host
// dispatcher plays secure storage: `host.secureStorage.get(name)` answers
// a value and, like the real service, registers it with the
// [SecretRegistry] for the reading plugin before answering, so the plugin
// can throw it one microtask after it was registered (the ordering case).
//
// Run this file alone, never two `dart test` processes in this package at
// once.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

// ===========================================================================
// Secrets.

/// Registered by the dispatcher when the plugin reads it (same call).
const _tok = 'tokSECRETalpha0001';

/// Registered before each load (secure storage preloaded, `beforeLoad`).
const _pre = 'preSECRETbravo0002';

/// Registered; the plugin is handed its base64 form.
const _enc = 'encSECRETcharlie0003';

/// Registered; the plugin is handed it percent-encoded (lower-case hex).
const _pct = 'pct SECRET/delta?0004=x';

/// Registered for another plugin only.
const _foreign = 'otherSECRETfoxtrot0006';

/// Never registered: hidden by the pattern rules alone.
const _bearer = 'abcDEF1234567890xyz';

/// A descriptor header value the plugin logs before returning it.
const _header = 'hdrSECRETcustom7781';

const _otherPlugin = 'test.redaction.other';

/// [_pct] percent-encoded with lower-case hex digits.
final _pctForm = Uri.encodeComponent(_pct)
    .replaceAllMapped(RegExp('%[0-9A-F]{2}'), (m) => m[0]!.toLowerCase());

/// What `host.secureStorage.get(name)` answers, and what it registers
/// (for which plugin: null means the reading plugin).
final _values =
    <String, ({String answer, String? register, String? registerFor})>{
      'tok': (answer: _tok, register: _tok, registerFor: null),
      'pre': (answer: _pre, register: null, registerFor: null),
      'b64': (
        answer: base64.encode(utf8.encode(_enc)),
        register: _enc,
        registerFor: null,
      ),
      'pct': (answer: _pctForm, register: _pct, registerFor: null),
      'foreign': (
        answer: _foreign,
        register: _foreign,
        registerFor: _otherPlugin,
      ),
      'bearer': (answer: 'Bearer $_bearer', register: null, registerFor: null),
    };

// ===========================================================================
// The plugin.

/// `search({ text: 'mode:name:n' })`: reads secret `name` (if given) from
/// secure storage and fails in the way `mode` names, padded with `n`
/// characters where it says so.
const _source = r'''
var HDR = 'hdrSECRETcustom7781';
function pad(n) { var s = ''; while (s.length < n) s += 'x'; return s; }
async function search(q, page) {
  var parts = q.text.split(':');
  var mode = parts[0];
  var s = parts.length > 1 && parts[1] ? await host.secureStorage.get(parts[1]) : '';
  var n = parts.length > 2 ? Number(parts[2]) : 0;
  switch (mode) {
    case 'reported':
      throw host.PluginError('rate-limited', 'store said ' + s, { retryAfterSeconds: 30 });
    case 'reported-pad':
      throw host.PluginError('auth-required', pad(n) + s, { reason: 'cancelled' });
    case 'error': throw new Error('boom ' + s);
    case 'error-pad': throw new Error(pad(n) + s);
    case 'type-error': throw new TypeError('typed ' + s);
    case 'string': return Promise.reject('rejected ' + s);
    case 'thrown-string': throw s;
    case 'name': var e = new Error('named'); e.name = 'E' + s; throw e;
    case 'tostring':
      throw { toString: function () { return 'ts ' + s; }, message: 'm ' + s, name: 'n ' + s };
    case 'stack': var e2 = new Error('stacked'); e2.stack = 'at ' + s; throw e2;
    case 'code': throw host.PluginError(s, 'c ' + s, { reason: s });
    case 'key': var o = { items: [] }; o[s] = function () {}; return o;
    case 'contract': return { items: s };
    case 'log': host.log.info('logged ' + s); throw new Error('after log ' + s);
  }
  return { items: [] };
}
async function getDetails(id) { return null; }
async function getDownload(id) {
  var file = { url: 'https://example.org/f1.mp3', sizeBytes: 100, mimeType: 'audio/mpeg' };
  if (id === 'hdr') {
    host.log.info('using header ' + HDR);
    return { files: [Object.assign({ headers: { 'x-custom': HDR } }, file)] };
  }
  if (id === 'throw-hdr') throw new Error('header was ' + HDR);
  if (id === 'report-hdr') throw host.PluginError('network', 'header was ' + HDR);
  return null;
}
''';

// ===========================================================================
// Harness.

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

final class _Dispatcher implements HostDispatcher {
  _Dispatcher(this.secrets);

  final SecretRegistry secrets;

  @override
  Future<Object?> dispatch(HostRequest request) async {
    if (request.member != 'secureStorage.get') return null;
    final v = _values[request.args.first]!;
    final register = v.register;
    if (register != null) {
      secrets.add(v.registerFor ?? request.pluginId, register);
    }
    return v.answer;
  }
}

final class _Observer extends PluginCallObserver {
  final faults = <PluginFaultEvent>[];

  @override
  void faulted(PluginFaultEvent event) => faults.add(event);
}

final class _Tee implements PluginLogSink {
  _Tee(this.store);

  final PluginLogStore store;
  final entries = <PluginLogEntry>[];

  @override
  void add(PluginLogEntry entry) {
    entries.add(entry);
    store.add(entry);
  }
}

final class _Ctx implements MigrationContext {
  _Ctx(this.db);
  final LibraryDatabase db;

  @override
  Future<void> execute(String sql, [List<Object?> parameters = const []]) =>
      db.customStatement(sql, parameters);

  @override
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) async => [for (final r in await db.customSelect(sql).get()) r.data];
}

late Directory _dir;
var _n = 0;

final class _Lab {
  _Lab._(this.db);

  static Future<_Lab> open() async {
    final db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    return _Lab._(db).._wire();
  }

  final LibraryDatabase db;
  final secrets = InMemorySecretRegistry();
  final observers = <String, _Observer>{};
  final table = GatewayPluginTable();
  final suspensions = <PluginSuspensionChange>[];
  late final PluginLogStore logs;
  late final _Tee sink;
  late final _Dispatcher dispatcher;
  late final PluginScheduler scheduler;
  late final PluginGateway gateway;
  late final StreamSubscription<PluginSuspensionChange> _changes;

  void _wire() {
    // The fake clock never fires the delayed flush: rows are written only
    // when the test flushes (or reads).
    logs = PluginLogStore(db, secrets: secrets, clock: FakeClock());
    sink = _Tee(logs);
    dispatcher = _Dispatcher(secrets);
    scheduler = PluginScheduler(
      hostDispatcher: dispatcher,
      logSink: sink,
      secrets: secrets,
      observerFor: (id) => observers.putIfAbsent(id, _Observer.new),
      // Like `PluginSecureStorageService.preloadSecrets`: the stored value
      // is registered before the plugin's code runs.
      beforeLoad: (id) async => secrets.add(id, _pre),
      signInFlavour: SignInFlavour.open,
    );
    _changes = scheduler.suspensionChanges.listen(suspensions.add);
    gateway = PluginGateway(
      scheduler: scheduler,
      plugins: table,
      logSink: sink,
      secrets: secrets,
      // Every read moves two hours on, so the back-off a reported
      // `rate-limited` starts (task 4.9) is over before the next call.
      now: () => _clock = _clock.add(const Duration(hours: 2)),
    );
  }

  var _clock = DateTime.utc(2026, 12, 18);

  /// Registers a plugin running [source] (default [_source]).
  Future<String> install({String? id, String source = _source}) async {
    final pluginId = id ?? 'test.redaction.p${_n++}';
    final file = File('${_dir.path}/$pluginId-${_n++}.js')
      ..writeAsStringSync(source);
    const caps = {PluginCapability.search, PluginCapability.source};
    await scheduler.register(
      PluginBundle(
        pluginId: pluginId,
        capabilities: caps,
        bundlePath: file.path,
        sha256: _sha(file.readAsBytesSync()),
        networkDomains: const ['example.org'],
        secureStorage: true,
      ),
    );
    table.put(
      GatewayPlugin(
        pluginId: pluginId,
        capabilities: caps,
        allowlist: DomainAllowlist.parse(const ['example.org']),
      ),
    );
    return pluginId;
  }

  /// `search` through the scheduler; the error comes back as a value.
  Future<Object?> call(String id, String text) => scheduler
      .call(
        id,
        'search',
        args: [
          {'text': text},
          null,
        ],
      )
      .then<Object?>((v) => v, onError: (Object e) => e);

  /// `search` through the gateway.
  Future<GatewayError> gatewayError(String id, String text) async {
    final r = await gateway.search(id, PluginSearchQuery(text: text));
    expect(r, isA<GatewayFailure<PluginSearchPage>>(), reason: '$r');
    return r.errorOrNull!;
  }

  List<PluginFaultEvent> faults(String id) => observers[id]?.faults ?? [];

  Future<String> everythingStored() async {
    final rows = await db.customSelect('SELECT * FROM plugin_logs').get();
    return rows.map((r) => r.data.toString()).join('\n');
  }

  Future<void> dispose() async {
    await _changes.cancel();
    await scheduler.dispose();
    await logs.dispose();
    await db.close();
  }
}

/// Every text [x] carries outward: its `toString`, and for errors and
/// faults every message and thrown field.
String _texts(Object? x) {
  final out = StringBuffer('$x\n');
  switch (x) {
    case PluginFault():
      out
        ..writeln(x.message)
        ..writeln(x.thrown?.name)
        ..writeln(x.thrown?.message)
        ..writeln(x.thrown?.code)
        ..writeln(x.thrown?.reason)
        ..writeln(x.thrown);
    case PluginFaultEvent():
      out.write(_texts(x.fault));
    case PluginReportedError():
      out.writeln(x.message);
    case GatewayError():
      out.writeln(x.message);
  }
  return out.toString();
}

/// The forms of [secret] that must not appear: the value, and for the
/// encoded ones the encoding the plugin used.
List<String> _forms(String secret) => [
  secret,
  if (secret == _enc) base64.encode(utf8.encode(_enc)),
  if (secret == _pct) _pctForm,
];

void _hidden(Object? x, String secret) {
  final text = _texts(x);
  for (final f in _forms(secret)) {
    expect(text, isNot(contains(f)), reason: text);
  }
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    _dir = Directory.systemTemp.createTempSync('golpo-error-redaction-');
  });
  tearDownAll(() => _dir.deleteSync(recursive: true));

  late _Lab lab;
  setUp(() async => lab = await _Lab.open());
  tearDown(() => lab.dispose());

  group('reported errors (host.PluginError with a taxonomy code)', () {
    test('the message is redacted in GatewayError and in the scheduler\'s '
        'error; code, reason and retryAfterSeconds are kept', () async {
      final id = await lab.install();
      final e = await lab.gatewayError(id, 'reported:tok');
      expect(e.code, GatewayErrorCode.rateLimited);
      expect(e.retryAfterSeconds, 30);
      expect(e.message, 'store said $redactionMarker');
      _hidden(e, _tok);
      final r = await lab.call(id, 'reported:tok');
      expect(r, isA<PluginReportedRateLimit>());
      expect((r! as PluginReportedRateLimit).retryAfterSeconds, 30);
      _hidden(r, _tok);
      final auth = await lab.gatewayError(id, 'reported-pad:pre:4');
      expect(auth.code, GatewayErrorCode.authRequired);
      expect(auth.reason, 'cancelled');
      expect(auth.message, 'xxxx$redactionMarker');
      expect(lab.faults(id), isEmpty);
    });

    test('a secret registered by the host while answering the same call is '
        'already hidden when the plugin throws it', () async {
      final id = await lab.install();
      expect(
        SecretRedactor(lab.secrets).redactText(id, _tok),
        _tok,
        reason: 'not registered before the call',
      );
      final e = await lab.gatewayError(id, 'reported:tok');
      expect(e.message, 'store said $redactionMarker');
    });

    test('secrets from secure storage, a download header, encoded forms and '
        'credentials by pattern', () async {
      final id = await lab.install();
      for (final name in ['pre', 'b64', 'pct', 'bearer']) {
        final e = await lab.gatewayError(id, 'reported:$name');
        expect(e.message, contains(redactionMarker), reason: name);
        for (final s in [_pre, _enc, _pct, _bearer]) {
          _hidden(e, s);
        }
      }
      final d = await lab.gateway.getDownload(id, 'hdr');
      expect(d, isA<GatewaySuccess<DownloadDescriptor>>(), reason: '$d');
      final h = (await lab.gateway.getDownload(id, 'report-hdr')).errorOrNull!;
      expect(h.code, GatewayErrorCode.network);
      expect(h.message, 'header was $redactionMarker');
    });

    test(
      'a secret across the 200 character cut leaves no part of itself',
      () async {
        final id = await lab.install();
        for (final pad in [180, 185, 190, 192, 195, 197, 198, 199, 200]) {
          final e = await lab.gatewayError(id, 'reported-pad:tok:$pad');
          final message = e.message!;
          expect(message.length, lessThanOrEqualTo(maxPluginErrorMessageChars));
          expect(
            message,
            isNot(contains(_tok.substring(0, 3))),
            reason: '$pad',
          );
          final r = await lab.call(id, 'reported-pad:tok:$pad');
          final m = (r! as PluginReportedError).message;
          expect(m.length, lessThanOrEqualTo(maxPluginErrorMessageChars));
          expect(m, isNot(contains(_tok.substring(0, 3))), reason: '$pad');
        }
      },
    );

    test(
      'per plugin: another plugin\'s secret is not applied, its own is',
      () async {
        // Decision: a plugin's error text is redacted with its own secrets
        // only, like its log. Storage is isolated per plugin, so a plugin can
        // hold another plugin's secret only from outside the host.
        final id = await lab.install();
        final e = await lab.gatewayError(id, 'reported:foreign');
        expect(e.message, 'store said $_foreign');
        final other = await lab.install(id: _otherPlugin);
        final o = await lab.gatewayError(other, 'reported:tok');
        expect(o.message, 'store said $redactionMarker');
        expect(
          SecretRedactor(lab.secrets).redactText(other, _foreign),
          redactionMarker,
        );
        final mine = await lab.call(other, 'error:foreign');
        _hidden(mine, _foreign);
      },
    );
  });

  group('faults (any other throw or rejection)', () {
    for (final (mode, secret) in [
      ('error', 'tok'),
      ('type-error', 'pre'),
      ('string', 'tok'),
      ('thrown-string', 'tok'),
      ('name', 'tok'),
      ('tostring', 'tok'),
      ('stack', 'tok'),
      ('code', 'tok'),
      ('key', 'tok'),
      ('error', 'b64'),
      ('error', 'pct'),
      ('error', 'bearer'),
    ]) {
      test('$mode with $secret: the thrown error, PluginFault.thrown and the '
          'fault event are redacted', () async {
        final id = await lab.install();
        final r = await lab.call(id, '$mode:$secret');
        expect(r, isA<PluginFault>(), reason: '$r');
        final events = lab.faults(id);
        expect(events, hasLength(1));
        for (final s in [_tok, _pre, _enc, _pct, _bearer]) {
          _hidden(r, s);
          _hidden(events.single, s);
        }
        final e = await lab.gatewayError(id, '$mode:$secret');
        expect(e.code, GatewayErrorCode.pluginFault);
        expect(e.message, isNull);
      });
    }

    test('the reason and the plugin\'s other text are kept', () async {
      final id = await lab.install();
      final r = (await lab.call(id, 'error:tok'))! as PluginFault;
      expect(r.reason, PluginFaultReason.exception);
      expect(r.entryPoint, 'search');
      expect(r.message, 'Error: boom $redactionMarker');
      expect(r.thrown!.name, 'Error');
      expect(r.thrown!.message, 'boom $redactionMarker');
      final code = (await lab.call(id, 'code:tok'))! as PluginFault;
      expect(code.thrown!.code, redactionMarker);
      expect(code.thrown!.reason, redactionMarker);
      expect(code.thrown!.message, 'c $redactionMarker');
    });

    test('a secret across the cut of a long message leaves at most fewer '
        'than minRedactedSecretChars of its start', () async {
      final id = await lab.install();
      // The shim keeps 4096 bytes of a message: these leave 10, 8 and 6
      // characters of the secret before its cut.
      for (final pad in [4086, 4088, 4090]) {
        final r = await lab.call(id, 'error-pad:tok:$pad');
        final text = _texts(r);
        expect(
          text,
          isNot(contains(_tok.substring(0, minRedactedSecretChars))),
          reason: '$pad',
        );
        expect(
          (r! as PluginFault).message.length,
          lessThanOrEqualTo(maxWorkerErrorChars),
        );
      }
      for (final event in lab.faults(id)) {
        expect(
          _texts(event),
          isNot(contains(_tok.substring(0, minRedactedSecretChars))),
        );
      }
    });

    test('a contract refusal reported by the gateway: the event is '
        'redacted', () async {
      final id = await lab.install();
      final e = await lab.gatewayError(id, 'contract:tok');
      expect(e.reason, 'invalid-output');
      final event = lab.faults(id).single;
      expect(event.hostDetected, isTrue);
      _hidden(event, _tok);
    });

    test('a load fault (top-level throw) is redacted', () async {
      final id = 'test.redaction.load${_n++}';
      lab.secrets.add(id, _pre);
      await lab.install(
        id: id,
        source: "throw new Error('at load $_pre');\n$_source",
      );
      final r = await lab.call(id, 'error:tok');
      expect(r, isA<PluginFault>());
      _hidden(r, _pre);
      final event = lab.faults(id).single;
      expect(event.callId, isNull);
      _hidden(event, _pre);
      expect((r! as PluginFault).message, contains(redactionMarker));
    });

    test('repeated faults suspend the plugin: no event, error or '
        'suspension shows the secret', () async {
      final id = await lab.install();
      for (var i = 0; i < pluginFaultSuspendThreshold; i++) {
        _hidden(await lab.call(id, 'error:tok'), _tok);
      }
      expect(lab.scheduler.suspensionOf(id), isNotNull);
      final after = await lab.call(id, 'error:tok');
      expect(after, isA<PluginSuspended>());
      for (final x in [
        ...lab.faults(id),
        lab.scheduler.suspensionOf(id),
        ...lab.suspensions,
        after,
        await lab.gatewayError(id, 'error:tok'),
      ]) {
        _hidden(x, _tok);
      }
    });

    test('a runtime without a registry still hides credentials by '
        'pattern', () async {
      final file = File('${_dir.path}/bare-${_n++}.js')
        ..writeAsStringSync(_source);
      final runtime = PluginRuntime(
        PluginBundle(
          pluginId: 'test.redaction.bare',
          capabilities: const {PluginCapability.search},
          bundlePath: file.path,
          sha256: _sha(file.readAsBytesSync()),
          secureStorage: true,
        ),
        hostDispatcher: lab.dispatcher,
        signInFlavour: SignInFlavour.open,
      );
      addTearDown(runtime.dispose);
      final r = await runtime
          .run('search', [
            {'text': 'error:bearer'},
            null,
          ])
          .then<Object?>((v) => v, onError: (Object e) => e);
      expect(
        (r! as PluginFault).message,
        'Error: boom Bearer $redactionMarker',
      );
    });
  });

  group('the plugin log', () {
    test('a value logged in the same call before it is returned in a '
        'descriptor is hidden in the stored row, query and export', () async {
      final id = await lab.install();
      final d = await lab.gateway.getDownload(id, 'hdr');
      expect(d, isA<GatewaySuccess<DownloadDescriptor>>(), reason: '$d');
      // Added (and redacted) before the header was registered.
      expect(lab.sink.entries.where((e) => !e.fromHost), hasLength(1));
      expect(lab.logs.bufferedEntries, greaterThan(0));
      await lab.logs.flush();
      expect(await lab.everythingStored(), isNot(contains(_header)));
      final rows = await lab.logs.query(id);
      expect(
        rows.map((r) => r.message),
        contains('using header $redactionMarker'),
      );
      final exported = await lab.logs.export(id);
      expect(exported.map((r) => r.message).join(), isNot(contains(_header)));
      // The fault of a later call is redacted too.
      final f = await lab.gateway.getDownload(id, 'throw-hdr');
      expect(f.errorOrNull!.code, GatewayErrorCode.pluginFault);
      _hidden(lab.faults(id).single, _header);
    });

    test('a row written before its secret was registered is redacted when '
        'read (query, watch, export)', () async {
      final id = await lab.install();
      const lateSecret = 'lateSECRETgolf0007';
      lab.logs.add(
        PluginLogEntry(
          pluginId: id,
          time: DateTime.utc(2026),
          level: PluginLogLevel.info,
          message: 'early $lateSecret',
        ),
      );
      await lab.logs.flush();
      lab.secrets.add(id, lateSecret);
      // Rows are not rewritten in the database ...
      expect(await lab.everythingStored(), contains(lateSecret));
      // ... but never read back unredacted.
      expect(
        (await lab.logs.query(id)).single.message,
        'early $redactionMarker',
      );
      final watched = await lab.logs.watch(id).first;
      expect(watched.single.message, 'early $redactionMarker');
      expect(
        (await lab.logs.export(id)).single.message,
        'early $redactionMarker',
      );
    });

    test('a plugin that logs and throws a same-call secret: nothing stored, '
        'thrown or observed shows it', () async {
      final id = await lab.install();
      final r = await lab.call(id, 'log:tok');
      _hidden(r, _tok);
      _hidden(lab.faults(id).single, _tok);
      await lab.logs.flush();
      expect(await lab.everythingStored(), isNot(contains(_tok)));
    });
  });
}
