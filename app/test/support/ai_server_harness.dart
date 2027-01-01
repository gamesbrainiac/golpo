/// TEST ONLY: an AI server on loopback, and the app's real client led to it.
/// Every address the app connects to is recorded and really leads to this
/// computer, so no test leaves it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show Key;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_connection.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo/features/settings/ai_server/ai_summaries_visibility.dart';
import 'package:golpo/platform/local_network/local_network_access.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import 'replace_unlink_harness.dart' show MemorySettingsStore;
import 'shell_harness.dart';

const homeAddress = 'http://192.168.1.20:11434/v1';
const homeOrigin = 'http://192.168.1.20:11434';
const secretToken = 'sk-very-secret-4711';

typedef SeenAiRequest = ({
  String method,
  String path,
  String? authorization,
  String body,
});

/// The server, the storage of the device and what connects the app to both.
final class AiServerLab {
  AiServerLab._(this._server) {
    _server.listen((request) async {
      seen.add((
        method: request.method,
        path: request.uri.path,
        authorization: request.headers.value(HttpHeaders.authorizationHeader),
        body: await utf8.decodeStream(request),
      ));
      if (hold case final gate?) await gate.future;
      request.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(answer);
      // The app may have hung up in the meantime.
      await request.response.close().then<void>((_) {}, onError: (_) {});
    });
  }

  /// Call it in `setUp` or in `runAsync`: it needs real time.
  static Future<AiServerLab> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    return AiServerLab._(server);
  }

  final HttpServer _server;
  final store = InMemorySecureKeyValueStore();

  /// The settings of the library. The server was set up by this install,
  /// unless a test clears them.
  final settings = MemorySettingsStore()
    ..values[aiServerRecordSettingKey] = 'kept';
  final List<SeenAiRequest> seen = [];

  /// The addresses that were connected to, as `address:port`.
  final List<String> connected = [];

  int status = 200;
  String answer = modelList(['gemma4:12b', 'qwen3.5:4b']);

  /// Set it to keep every answer back until it is completed.
  Completer<void>? hold;

  /// Instead of the real client led to this server, for a test of a company
  /// whose address is HTTPS and must not be reached.
  AiServerConnector? connectorOverride;

  /// Whether nothing answers at the address.
  bool down = false;

  /// The system's hold on the home network; open unless a test closes it.
  final network = FakeLocalNetwork();

  /// What the names of servers lead to; any other name is not found.
  final Map<String, List<String>> names = {};
  late final resolver = FakeNames(names);

  List<Override> get overrides => [
    ...overridesWithLibrary,
    aiServerRecordProvider.overrideWith((ref) => AiServerRecord(settings)),
  ];

  /// As [overrides], with the settings in the library database of the app.
  List<Override> get overridesWithLibrary => [
    aiSummariesShownProvider.overrideWithValue(true),
    aiServerSecureStoreProvider.overrideWithValue(store),
    localNetworkAccessProvider.overrideWithValue(network),
    aiServerResolverProvider.overrideWithValue(resolver),
    aiServerConnectorProvider.overrideWithValue(
      connectorOverride ??
          (address, token) => _Led(connectToAiServer(address, token), this),
    ),
  ];

  /// Runs [body] in real time, with its connections led to the server. The
  /// outcome comes back as a value: an error does not pass from the zone of
  /// real time to the one of the test.
  Future<T> _lead<T>(Future<T> Function() body) async {
    final outcome = await Zone.root.run(
      () => HttpOverrides.runWithHttpOverrides(
        () => IOOverrides.runWithIOOverrides(
          () => body().then<(T?, Object?)>(
            (value) => (value, null),
            onError: (Object error) => (null, error),
          ),
          _ToLoopback(this),
        ),
        _RealHttp(),
      ),
    );
    if (outcome.$2 case final error?) throw error;
    return outcome.$1 as T;
  }
}

/// A system that keeps the app from the home network as the test says.
final class FakeLocalNetwork implements LocalNetworkAccess {
  LocalNetworkStatus now = LocalNetworkStatus.allowed;

  /// The status after the question of Android.
  LocalNetworkStatus afterRequest = LocalNetworkStatus.allowed;
  LocalNetworkVerdict verdict = LocalNetworkVerdict.unknown;

  /// Runs before [verdict] is answered.
  Future<void> Function()? onProbe;

  /// Holds [status] until it is completed.
  Completer<void>? hold;

  int requests = 0;
  final List<String> probed = [];

  @override
  Future<LocalNetworkStatus> status() async {
    await hold?.future;
    return now;
  }

  @override
  Future<LocalNetworkStatus> request() async {
    requests++;
    return now = afterRequest;
  }

  @override
  Future<LocalNetworkVerdict> afterFailure(String host, int port) async {
    probed.add('$host:$port');
    await onProbe?.call();
    return verdict;
  }
}

/// A resolver that knows only [names], and records what it was asked.
final class FakeNames implements HostResolver {
  FakeNames(this.names);

  final Map<String, List<String>> names;
  final List<String> asked = [];

  /// Runs before a name is answered.
  Future<void> Function()? onLookup;

  @override
  Future<List<InternetAddress>> lookup(String host) async {
    asked.add(host);
    await onLookup?.call();
    return [
      for (final each in names[host] ?? const <String>[]) InternetAddress(each),
    ];
  }
}

String modelList(List<String> names) => jsonEncode({
  'object': 'list',
  'data': [
    for (final name in names) {'id': name, 'object': 'model'},
  ],
});

String chatAnswer(String text) => jsonEncode({
  'choices': [
    {
      'message': {'role': 'assistant', 'content': text},
    },
  ],
});

final class _Led implements AiServerConnection {
  const _Led(this._real, this._lab);

  final AiServerConnection _real;
  final AiServerLab _lab;

  @override
  Future<List<String>> models({CancelToken? cancel}) =>
      _lab._lead(() => _real.models(cancel: cancel));

  @override
  SummaryModel model(
    String name, {
    required AiServerConsent consent,
    required int contextTokens,
  }) => _LedModel(
    _real.model(name, consent: consent, contextTokens: contextTokens),
    _lab,
  );
}

final class _LedModel implements SummaryModel {
  const _LedModel(this._real, this._lab);

  final SummaryModel _real;
  final AiServerLab _lab;

  @override
  String get name => _real.name;

  @override
  int get contextTokens => _real.contextTokens;

  @override
  Future<SummaryAnswer> answer({
    required String instruction,
    required String text,
    CancelToken? cancel,
  }) => _lab._lead(
    () => _real.answer(instruction: instruction, text: text, cancel: cancel),
  );
}

/// The widget binding answers every `HttpClient` with a 400; not this one.
final class _RealHttp extends HttpOverrides {}

final class _ToLoopback extends IOOverrides {
  _ToLoopback(this._lab);

  final AiServerLab _lab;

  @override
  Future<ConnectionTask<Socket>> socketStartConnect(
    Object? host,
    int port, {
    Object? sourceAddress,
    int sourcePort = 0,
  }) {
    _lab.connected.add('${(host! as InternetAddress).address}:$port');
    if (_lab.down) throw const SocketException('refused at $homeAddress');
    return Zone.root.run(
      () =>
          Socket.startConnect(InternetAddress.loopbackIPv4, _lab._server.port),
    );
  }
}

AiServerLab? _lab;

/// The lab of the running test, for steps that share it.
Future<AiServerLab> aiServerLab(WidgetTester tester) async {
  if (_lab == null) {
    addTearDown(() => _lab = null);
    _lab = await tester.runAsync(AiServerLab.start);
  }
  return _lab!;
}

/// Lets real time and the app take turns until [done] holds.
Future<void> untilAi(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 500 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(done(), isTrue, reason: 'the server and the app came to rest');
}

/// Opens Settings > AI summaries over [lab].
Future<void> openAiServerScreen(WidgetTester tester, AiServerLab lab) =>
    pumpGolpoApp(tester, location: aiServerLocation, overrides: lab.overrides);

/// Types [address] and [token] and tests the connection to the end.
Future<void> testAiConnection(
  WidgetTester tester, {
  String? address,
  String? token,
}) async {
  if (address != null) {
    await tester.enterText(find.byKey(aiServerAddressKey), address);
  }
  if (token != null) {
    await tester.enterText(find.byKey(aiServerTokenKey), token);
  }
  await tester.pumpAndSettle();
  await tapAi(tester, aiServerTestKey, settle: false);
  await tester.pump();
  await untilAi(
    tester,
    () =>
        find.byKey(aiServerStopKey).evaluate().isEmpty &&
        find.byKey(aiServerMessageKey).evaluate().isNotEmpty,
  );
  await tester.pumpAndSettle();
}

/// Taps "Test connection" and stops at the explanation of the home network.
Future<void> startAiTest(WidgetTester tester, String address) async {
  await tester.enterText(find.byKey(aiServerAddressKey), address);
  await tester.pumpAndSettle();
  await tapAi(tester, aiServerTestKey, settle: false);
  final sheet = find.byKey(aiLocalNetworkSheetKey);
  for (var i = 0; i < 20 && sheet.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(sheet, findsOneWidget);
  await tester.pump(const Duration(seconds: 1));
}

/// Answers that explanation with the button [key], and waits for the outcome.
Future<void> answerAiExplanation(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.tap(find.byKey(key));
  await tester.pump();
  await untilAi(tester, () => find.byKey(aiServerStopKey).evaluate().isEmpty);
  await tester.pumpAndSettle();
}

Future<void> tapAi(WidgetTester tester, Key key, {bool settle = true}) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  if (settle) await tester.pumpAndSettle();
}

/// A server that is set up completely: address, token, model and consent, as
/// the version before several sources stored it. With the record that
/// `AiServerRecord` keeps, the app makes it the first source
/// ([firstAiSourceId]), in use.
Future<void> seedAiServer(
  SecureKeyValueStore store, {
  String address = homeAddress,
  String? token = secretToken,
  String? model = 'gemma4:12b',
  bool consent = true,
}) async {
  final app = SecureAiServerStore.before(store);
  final settings = AiServerSettings(app);
  await settings.setAddress(address);
  if (token != null) await settings.setToken(token);
  if (consent) await settings.giveConsent(AiServerAddress.parse(address));
  if (model != null) await app.writeModel(model);
}

/// Adds the source [id], complete unless told otherwise, as this version
/// stores it.
Future<void> seedAiSource(
  SecureKeyValueStore store,
  SettingsStore settings,
  String id, {
  String address = homeAddress,
  String? name,
  String? token = secretToken,
  String? model = 'gemma4:12b',
  int? contextTokens,
  bool consent = true,
  bool inUse = false,
  bool isPreparing = false,
}) async {
  final app = SecureAiServerStore(store, id);
  final source = AiServerSettings(app);
  await source.setAddress(address);
  if (token != null) await source.setToken(token);
  if (consent) await source.giveConsent(AiServerAddress.parse(address));
  await app.writeModel(model);
  await app.writeContextTokens(contextTokens);
  await app.writeName(
    name ?? aiSourceNameFor(AiServerAddress.parse(address), const []),
  );
  final record = AiServerRecord(settings);
  await record.markKept();
  await record.update((list) {
    final more = list.adding(AiSourceEntry(id, isPreparing: isPreparing));
    return inUse ? more.using(id) : more;
  });
}

/// Fails the next time the token of the server set up before is deleted.
void keepOldToken(InMemorySecureKeyValueStore store) {
  store.delay = () async {
    if (store.journal.last != 'delete golpo.ai-server.token') return;
    store
      ..delay = null
      ..failNext(SecureStoreOperation.delete, SecureStoreFailure.unavailable);
  };
}
