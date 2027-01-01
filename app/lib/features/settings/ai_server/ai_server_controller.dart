/// The user's AI server as the app sees it, and the model that summaries are
/// made with (add-book-summaries design D3, D4, D14 and D17).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_connection.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/platform/local_network/local_network_access.dart';
import 'package:golpo/platform/secure_storage/flutter_secure_key_value_store.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// The secure storage of the device. Tests put one in memory here.
final aiServerSecureStoreProvider = Provider<SecureKeyValueStore>(
  (ref) => FlutterSecureKeyValueStore(),
);

/// Where [AiServerRecord] is kept: the library database, which goes when the
/// app is deleted.
final aiServerRecordProvider = FutureProvider<AiServerRecord>(
  (ref) async => AiServerRecord(
    DriftSettingsStore(await ref.watch(libraryDatabaseProvider.future)),
  ),
);

/// Whether "Prepare while charging" is on; now and after each change.
final aiAheadProvider = StreamProvider<bool>((ref) async* {
  yield* (await ref.watch(aiServerRecordProvider.future)).watchPreparing();
});

/// What is set up. The token itself is not in here: it never leaves the store
/// and the connection.
final class AiServerSetup {
  const AiServerSetup({
    this.address,
    this.hasToken = false,
    this.hasConsent = false,
    this.isWithdrawalUnfinished = false,
    this.modelName,
    this.contextTokens = defaultContextTokens,
    this.model,
  });

  final AiServerAddress? address;

  /// Whether a token is saved for [address].
  final bool hasToken;

  /// Whether the user agreed to send text to [address].
  final bool hasConsent;

  /// Whether the user withdrew the consent but it could not be deleted. It
  /// counts for nothing; withdrawing again tries to delete it again.
  final bool isWithdrawalUnfinished;

  final String? modelName;
  final int contextTokens;

  /// Null when the address, the model or the consent is missing.
  final SummaryModel? model;

  AiServerSetup _withoutModel({bool withdrawn = false}) => AiServerSetup(
    address: address,
    hasToken: hasToken,
    hasConsent: hasConsent && !withdrawn,
    isWithdrawalUnfinished: isWithdrawalUnfinished || hasConsent && withdrawn,
    modelName: modelName,
    contextTokens: contextTokens,
  );
}

/// See [AiServerController].
final aiServerProvider =
    AsyncNotifierProvider<AiServerController, AiServerSetup>(
      AiServerController.new,
    );

/// The model to make summaries with, or null when anything is missing: the
/// address, the model, the consent, or for a moment while they are read or
/// changed.
///
/// Ask for it anew before each part of a longer text. After any change to the
/// server a model that was handed out earlier is dead: what it was doing fails
/// with [AiServerFailure.cancelled], and so does everything asked of it later.
/// To ask the user for the consent first, use `summaryModelAfterConsent`.
final summaryModelProvider = Provider<SummaryModel?>(
  (ref) => ref.watch(aiServerProvider).value?.model,
);

/// Reads and changes the user's AI server.
///
/// Every change ends what is running and drops the model that was handed out,
/// before the first value is written. Changes run one after the other. They
/// fail with an [AiServerException] for something that cannot be used (then
/// nothing has changed) and with a [SecureStoreException] when the storage of
/// the device fails; neither quotes a value.
class AiServerController extends AsyncNotifier<AiServerSetup> {
  late SecureAiServerStore _store;
  late AiServerSettings _settings;
  late Future<AiServerRecord> _record;
  late LocalNetworkAccess _access;
  late HostResolver _resolver;

  /// Cancelled when the server changes; everything that runs hangs on it.
  var _current = CancelToken();

  Future<void> _last = Future.value();

  /// Whether the user withdrew the consent and has not agreed since. The
  /// record says the same after a restart; this holds even when the record
  /// cannot be written.
  var _withdrawn = false;

  /// See [_ready].
  Future<void>? _prepared;

  @override
  Future<AiServerSetup> build() {
    _store = SecureAiServerStore(ref.watch(aiServerSecureStoreProvider));
    _settings = AiServerSettings(_store);
    _current = CancelToken();
    _prepared = null;
    _record = ref.watch(aiServerRecordProvider.future);
    _access = ref.watch(localNetworkAccessProvider);
    _resolver = ref.watch(aiServerResolverProvider);
    ref.onDispose(() => _current.cancel());
    return _load();
  }

  /// Deletes what an earlier install left in the keychain, before anything is
  /// read, sent or written. While that fails nothing can be used or saved.
  Future<void> _ready() =>
      _prepared ??= _wipeLeftovers().onError((Object error, StackTrace trace) {
        _prepared = null;
        Error.throwWithStackTrace(error, trace);
      });

  Future<void> _wipeLeftovers() async {
    final record = await _record;
    if (!await record.isFreshInstall()) return;
    await _store.wipe();
    await record.markKept();
  }

  /// Saves the address [typed]. Another scheme, host or port removes the
  /// token, the consent, the model and the context size of the one before.
  /// [token], when it is not empty, is saved for the new address.
  Future<void> saveServer(String typed, {String token = ''}) async {
    // Both are checked before anything changes.
    final next = AiServerAddress.parse(typed);
    if (token.isNotEmpty) AiServerToken.parse(token, next);
    if (token.isEmpty && state.value?.address == next) return;
    await _change(() async {
      if ((await _settings.address())?.origin != next.origin) {
        // First: while it cannot be turned off, no other server is saved.
        await (await _record).stopPreparing();
        await _store.writeModel(null);
        await _store.writeContextTokens(null);
        await _store.writeReached(null);
      }
      await _settings.setAddress(typed);
      if (token.isNotEmpty) await _settings.setToken(token);
    });
  }

  Future<void> removeToken() => _change(() => _settings.setToken(''));

  /// The models of the saved server. Sends its token and no book text, so it
  /// needs no consent (D17). Fails with an [AiServerException].
  Future<List<String>> listModels({CancelToken? cancel}) async {
    await _ready();
    await _last;
    final server = _current;
    final address = await _settings.address();
    if (address == null) {
      throw const AiServerException(AiServerFailure.invalidAddress);
    }
    final connect = ref.read(aiServerConnectorProvider);
    final connection = connect(address, await _settings.token());
    final either = _either(server, cancel);
    final names = await _reasoned(
      address,
      () => connection.models(cancel: either),
      either,
      retry: true,
    );
    unawaited(_noteReached(address));
    // A company's list also holds models that cannot chat.
    return AiCompany.forAddress(address)?.chatModels(names) ?? names;
  }

  /// [ask], with a refusal of the system told from a server that is not there.
  Future<T> _reasoned<T>(
    AiServerAddress address,
    Future<T> Function() ask,
    CancelToken cancel, {
    bool retry = false,
  }) => withLocalNetworkReason(
    address,
    ask,
    access: _access,
    resolver: _resolver,
    cancel: cancel,
    retry: retry,
  );

  Future<void> chooseModel(String name) async {
    if (name == state.value?.modelName) return;
    await _change(() => _store.writeModel(name));
  }

  Future<void> chooseContextTokens(int tokens) async {
    if (tokens == state.value?.contextTokens) return;
    await _change(() => _store.writeContextTokens(tokens));
  }

  /// The user agreed to send text to [shown], the address the question named.
  Future<void> giveConsent(AiServerAddress shown) => _change(() async {
    await _settings.giveConsent(shown);
    await (await _record).markKept();
    _withdrawn = false;
  });

  /// From here on the stored consent counts for nothing, also when deleting it
  /// fails and the app starts again; see
  /// [AiServerSetup.isWithdrawalUnfinished].
  Future<void> withdrawConsent() => _change(() async {
    await _markWithdrawn();
    await _store.writeConsent(null);
  });

  Future<void> _markWithdrawn() async {
    _withdrawn = true;
    try {
      await (await _record).markWithdrawn();
    } on Object {
      // Deleting the consent is what counts, and is tried in any case. Only
      // when both storages fail does nothing outlive a restart; the user has
      // then been told that the withdrawal failed.
    }
  }

  /// Removes all six values, the token first.
  Future<void> remove() => _change(() async {
    await _markWithdrawn();
    try {
      await (await _record).stopPreparing();
    } on Object {
      // Removing the token counts more. Without an address nothing is made,
      // and saving the next one tries this again.
    }
    await _settings.remove();
    await _store.writeModel(null);
    await _store.writeContextTokens(null);
    await _store.writeReached(null);
  });

  /// Whether a request to the saved server now brings up no question of the
  /// system about the home network. For work that nobody waits for; one that
  /// the user asks for explains the question instead (`askForLocalNetwork`).
  ///
  /// iOS asks at the first connection and does not say whether it has asked,
  /// so there the server must have been reached before, and in the home
  /// network when it is there now.
  Future<bool> canConnectWithoutQuestion() async {
    final address = state.value?.address;
    if (address == null) return false;
    final status = await _access.status();
    if (status == LocalNetworkStatus.allowed ||
        status == LocalNetworkStatus.unknown) {
      return true;
    }
    final reached = status == LocalNetworkStatus.askedOnConnect
        ? await _store.readReached()
        : AiServerReached.elsewhere;
    if (reached != AiServerReached.elsewhere) return reached != null;
    return !(await homeHostOf(address, _resolver)).maybeHome;
  }

  /// Remembers for [canConnectWithoutQuestion] that [address] has answered.
  Future<void> _noteReached(AiServerAddress address) async {
    try {
      if (await _access.status() != LocalNetworkStatus.askedOnConnect) return;
      if (await _store.readReached() == AiServerReached.home) return;
      final (:maybeHome, :host) = await homeHostOf(address, _resolver);
      if (maybeHome && host == null) return;
      final where = maybeHome
          ? AiServerReached.home
          : AiServerReached.elsewhere;
      // In turn with the changes: another address may be saved by now.
      final done = _last.then((_) async {
        if ((await _settings.address())?.origin != address.origin) return;
        await _store.writeReached(where);
      });
      _last = done.then<void>((_) {}, onError: (_) {});
      await done;
    } on Object {
      // Nothing is made ahead of time then; what the user asked for is done.
    }
  }

  Future<void> _change(Future<void> Function() write) {
    _drop();
    final done = _last.then((_) async {
      // The first read is over before anything is written, or its result
      // would replace the one of this change.
      await future.then<void>((_) {}, onError: (_) {});
      // A change before this one may have handed out a model again.
      _drop();
      final before = state.value;
      try {
        await _ready();
        await write();
      } finally {
        var read = await AsyncValue.guard(_load);
        // A storage that cannot even be read must not hide the way to try
        // the withdrawal again.
        if (read.hasError && _withdrawn && before != null) {
          read = AsyncData(before._withoutModel(withdrawn: true));
        }
        if (ref.mounted) state = read;
      }
    });
    _last = done.then<void>((_) {}, onError: (_) {});
    return done;
  }

  /// Ends what is running and takes the model back.
  void _drop() {
    _current.cancel();
    _current = CancelToken();
    if (state.value case final setup? when setup.model != null) {
      state = AsyncData(setup._withoutModel());
    }
  }

  Future<AiServerSetup> _load() async {
    await _ready();
    final address = await _settings.address();
    if (address == null) return const AiServerSetup();
    final token = await _settings.token();
    final stored = await _settings.consent();
    final withdrawn = _withdrawn || await (await _record).isWithdrawn();
    final consent = withdrawn ? null : stored;
    final name = await _store.readModel();
    final contextTokens =
        await _store.readContextTokens() ?? defaultContextTokens;
    return AiServerSetup(
      address: address,
      hasToken: token != null,
      hasConsent: consent != null,
      isWithdrawalUnfinished: withdrawn && stored != null,
      modelName: name,
      contextTokens: contextTokens,
      model: name == null || consent == null
          ? null
          : _RevocableModel(
              ref
                  .read(aiServerConnectorProvider)(address, token)
                  .model(name, consent: consent, contextTokens: contextTokens),
              _current,
              (ask, cancel) async {
                final answer = await _reasoned(address, ask, cancel);
                unawaited(_noteReached(address));
                return answer;
              },
            ),
    );
  }
}

/// A model that stops for good when [_server] is cancelled.
final class _RevocableModel implements SummaryModel {
  const _RevocableModel(this._model, this._server, this._reasoned);

  final SummaryModel _model;
  final CancelToken _server;
  final Future<SummaryAnswer> Function(
    Future<SummaryAnswer> Function() ask,
    CancelToken cancel,
  )
  _reasoned;

  @override
  String get name => _model.name;

  @override
  int get contextTokens => _model.contextTokens;

  @override
  Future<SummaryAnswer> answer({
    required String instruction,
    required String text,
    CancelToken? cancel,
  }) {
    final either = _either(_server, cancel);
    return _reasoned(
      () => _model.answer(instruction: instruction, text: text, cancel: either),
      either,
    );
  }
}

/// A token that is cancelled with [a] or [b].
CancelToken _either(CancelToken a, CancelToken? b) {
  final either = CancelToken();
  for (final token in [a, ?b]) {
    // `onCancel` answers a moment later, so one that is over counts at once.
    if (token.isCancelled) either.cancel();
    token.onCancel(either.cancel);
  }
  return either;
}
