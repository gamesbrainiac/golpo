/// Steps of the host API surface scenarios (task PLG-302, plugin-host-api
/// spec, "Host API surface and versioning"), run against a real worker
/// isolate and the real QuickJS runtime.
///
/// "the plugin is loaded" and "the plugin reads {string}" are generic: they
/// load (once per scenario) a small plugin built from what earlier steps
/// set (`declared`: its `apiVersion`, `host`: the API the host supports),
/// so later scenarios that reuse them only add Given steps.
///
/// The plugin declares `search` and `account` (unless "a plugin that does
/// not declare the {string} capability" said otherwise), so a scenario can
/// also call `signIn`, which opens a sign-in sheet on its declared sign-in
/// domain through the real [SignInService] (task 4.21, the plugin-sandbox
/// scenario "Time waiting for the user is not counted"). The scenario's
/// clock is a [FakeClock] (`ctx['clock']`): its deadlines move only when a
/// step advances it, and the app's sheet is a [ScenarioSignInPresenter]
/// (`ctx['signInPresenter']`).
library;

import 'dart:async';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../runtime/watchdog_test.dart' show FakeClock;

/// The plugin: `search(mode, arg)` tampers with `host`, inspects it, reads
/// an expression, or calls `host.fetch`.
const _bundleSource = r'''
var myFetch = function () { return 'evil'; };
async function search(mode, arg) {
  switch (mode) {
    case 'tamper': {
      const tries = [];
      for (const f of [() => (0, eval)(arg), () => { host.extra = 1; }]) {
        try { f(); tries.push('no error'); }
        catch (e) { tries.push(e instanceof TypeError ? 'TypeError' : 'other'); }
      }
      return tries;
    }
    case 'inspect':
      return {
        fetchIsTheHosts: typeof host.fetch === 'function' && host.fetch !== myFetch,
        hasExtra: 'extra' in host,
        frozen: Object.isFrozen(host),
      };
    case 'read': {
      const v = (0, eval)(arg);
      const type = typeof v;
      return { type, value: type === 'string' || type === 'number' ||
                            type === 'boolean' ? v : null };
    }
    case 'fetch':
      return await host.fetch(arg);
  }
  return null;
}
async function getDetails(id) { return id; }
async function signIn() {
  const r = await host.auth.openSignIn({ url: 'https://accounts.example.org/login' });
  return { callbackUrl: r.callbackUrl };
}
async function signOut() { return null; }
async function getAccount() { return null; }
async function acquire() { return null; }
''';

const _pluginId = 'org.example.hostobject';

/// The scenario plugin's manifest as the sign-in service sees it.
PluginManifest _manifest() {
  final parsed = parseManifestJson({
    'id': _pluginId,
    'name': 'Host Object',
    'version': '1.0.0',
    'author': {'name': 'Test'},
    'description': 'TEST ONLY',
    'apiVersion': '1.0',
    'capabilities': ['search', 'account'],
    'permissions': {
      'network': ['example.org', 'accounts.example.org'],
      'signIn': ['accounts.example.org'],
      'secureStorage': true,
    },
    'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
  });
  return (parsed as ManifestParsed).manifest;
}

/// The app's sign-in sheets in a scenario: every sheet waits until a step
/// answers it. The scenario plugin is first-party, so no unverified-plugin
/// warning is asked for (an unexpected one is refused).
final class ScenarioSignInPresenter implements SignInPresenter {
  final sheets = <SignInSheetRequest>[];
  final _answers = <Completer<SignInSheetResult>>[];
  final _shown = StreamController<void>.broadcast();

  @override
  Future<SignInWarningChoice> warnUnverified(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async => SignInWarningChoice.unavailable;

  @override
  Future<SignInSheetResult> present(
    SignInSheetRequest request, {
    required Future<void> close,
  }) {
    final answer = Completer<SignInSheetResult>();
    sheets.add(request);
    _answers.add(answer);
    unawaited(
      close.then((_) {
        if (!answer.isCompleted) answer.complete(const SignInSheetCancelled());
      }),
    );
    _shown.add(null);
    return answer.future;
  }

  /// Completes when a sheet is showing (or fails after [timeout]).
  Future<SignInSheetRequest> waitForSheet({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (sheets.isEmpty) {
      await _shown.stream.first.timeout(timeout);
    }
    return sheets.last;
  }

  /// The latest sheet ends on [callbackUrl], with the page's [cookies] (the
  /// service keeps only the ones the plugin asked for).
  void complete(
    String callbackUrl, {
    List<SignInCapturedCookie> cookies = const [],
  }) {
    final answer = _answers.last;
    if (!answer.isCompleted) {
      answer.complete(
        SignInSheetCompleted(callbackUrl: callbackUrl, cookies: cookies),
      );
    }
  }

  /// The user closes the latest sheet.
  void cancel() {
    final answer = _answers.last;
    if (!answer.isCompleted) answer.complete(const SignInSheetCancelled());
  }
}

/// Answers every host request with its member and arguments, except
/// sign-in, which goes to the real [SignInService].
final class _EchoDispatcher implements HostDispatcher {
  _EchoDispatcher(this.signIn);

  final SignInService signIn;
  final requests = <HostRequest>[];

  @override
  Future<Object?> dispatch(HostRequest request) async {
    requests.add(request);
    if (request.member == 'auth.openSignIn') {
      return signIn.openSignIn(request);
    }
    return {'member': request.member, 'args': request.args};
  }
}

/// The host requests the scenario plugin made so far.
List<HostRequest> scenarioHostRequests(ScenarioContext ctx) =>
    (ctx['dispatcher']! as _EchoDispatcher).requests;

/// The scenario's loaded plugin, loading it first when needed.
Future<PluginRuntime> scenarioPlugin(ScenarioContext ctx) => _plugin(ctx);

Future<PluginRuntime> _plugin(ScenarioContext ctx) async {
  final existing = ctx['runtime'];
  if (existing is PluginRuntime) return existing;
  final dir = Directory.systemTemp.createTempSync('golpo-host-object-');
  addTearDown(() => dir.deleteSync(recursive: true));
  final file = File('${dir.path}/plugin.js')..writeAsStringSync(_bundleSource);
  final declared = ctx['declared'];
  final host = ctx['host'];
  final account = ctx['withoutAccount'] != true;
  final manifest = _manifest();
  final presenter = ScenarioSignInPresenter();
  final clock = FakeClock();
  final dispatcher = _EchoDispatcher(
    SignInService(
      presenter: presenter,
      manifests: (id) => account && id == _pluginId ? manifest : null,
      trust: (_) => TrustLevel.firstParty,
      flavour: SignInFlavour.open,
    ),
  );
  final runtime = PluginRuntime(
    PluginBundle(
      pluginId: _pluginId,
      capabilities: {
        PluginCapability.search,
        if (account) PluginCapability.account,
      },
      bundlePath: file.path,
      sha256: hexOf(const DartSha256().hashSync(file.readAsBytesSync()).bytes),
      apiVersion: declared is ApiVersion ? declared : const ApiVersion(1, 0),
      networkDomains: const ['example.org'],
      // Set by "a plugin without the {string} permission" (PLG-307).
      secureStorage: ctx['secureStorage'] == true,
    ),
    hostApi: HostApiSurface(
      supported: host is HostApiSupport ? host : hostSupportedApi,
    ),
    hostDispatcher: dispatcher,
    clock: clock,
    signInFlavour: SignInFlavour.open,
  );
  addTearDown(runtime.dispose);
  await runtime.load();
  ctx['runtime'] = runtime;
  ctx['dispatcher'] = dispatcher;
  ctx['clock'] = clock;
  ctx['signInPresenter'] = presenter;
  return runtime;
}

Future<Object?> _search(
  ScenarioContext ctx,
  String mode, [
  Object? arg,
]) async => (await _plugin(ctx)).call('search', [mode, arg]);

void _expect(bool ok, String message) {
  if (!ok) throw StateError(message);
}

void registerHostObjectSteps(StepRegistry registry) {
  registry
    ..define('the plugin is loaded', (ctx, args) async {
      // A plugin-sandbox scenario with a hostile fixture (PLG-216) loads it
      // through its own lab.
      final sandboxLoad = ctx['sandbox.load'];
      if (sandboxLoad is Future<void> Function()) return sandboxLoad();
      await _plugin(ctx);
    })
    ..define(
      'the plugin assigns {string} or adds a property to the host object',
      (ctx, args) async {
        ctx['tries'] = await _search(ctx, 'tamper', args[0]! as String);
      },
    )
    ..define('the assignment has no effect', (ctx, args) async {
      final tries = ctx['tries'];
      _expect(tries is List, 'The plugin did not tamper: $tries');
      // The given code runs through indirect eval, in sloppy mode, where a
      // failed assignment is silent; strict code gets a TypeError. Either
      // way nothing may change.
      _expect(
        (tries! as List).every((t) => t == 'TypeError' || t == 'no error'),
        'Unexpected outcome $tries',
      );
      final state = await _search(ctx, 'inspect');
      _expect(
        state is Map &&
            state['fetchIsTheHosts'] == true &&
            state['hasExtra'] == false &&
            state['frozen'] == true,
        'The host object changed: $state',
      );
    })
    ..define("the host's own calls are unaffected", (ctx, args) async {
      final result = await _search(ctx, 'fetch', 'https://example.org/a');
      final dispatcher = ctx['dispatcher']! as _EchoDispatcher;
      _expect(
        dispatcher.requests.length == 1 &&
            dispatcher.requests.single.member == 'fetch',
        'host.fetch did not reach the host: ${dispatcher.requests}',
      );
      _expect(
        result is Map && result['member'] == 'fetch',
        'Unexpected host.fetch result $result',
      );
    })
    ..define('the plugin reads {string}', (ctx, args) async {
      ctx['read'] = await _search(ctx, 'read', args[0]! as String);
    })
    // Sign-in absent without the account capability (PLG-408): the
    // scenario plugin then declares only search.
    ..define('a plugin that does not declare the {string} capability', (
      ctx,
      args,
    ) {
      _expect(args[0] == 'account', 'unexpected capability ${args[0]}');
      _expect(ctx['runtime'] == null, 'the plugin is already loaded');
      ctx['withoutAccount'] = true;
    })
    ..define('no sign-in sheet can be opened by that plugin', (
      ctx,
      args,
    ) async {
      final tried = await _search(
        ctx,
        'read',
        '(() => { try { host.auth.openSignIn({ url: '
            "'https://accounts.example.org/' }); return 'called'; } "
            "catch (e) { return e instanceof TypeError ? 'TypeError' : "
            "'other'; } })()",
      );
      _expect(
        tried is Map && tried['value'] == 'TypeError',
        'host.auth.openSignIn was reachable: $tried',
      );
      final dispatcher = ctx['dispatcher']! as _EchoDispatcher;
      _expect(
        dispatcher.requests.every((r) => !r.member.startsWith('auth.')),
        'a sign-in request reached the host: ${dispatcher.requests}',
      );
    })
    ..define('it reads {string}', (ctx, args) {
      final read = ctx['read'];
      _expect(
        read is Map && read['type'] == 'string' && read['value'] == args[0],
        'Expected the string "${args[0]}", read $read',
      );
    });
}
