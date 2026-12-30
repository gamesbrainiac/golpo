/// The user's AI server as the app sees it, and the model that summaries are
/// made with (add-book-summaries design D3, D4, D14 and D17).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/settings/ai_server/ai_server_connection.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/platform/secure_storage/flutter_secure_key_value_store.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// The secure storage of the device. Tests put one in memory here.
final aiServerSecureStoreProvider = Provider<SecureKeyValueStore>(
  (ref) => FlutterSecureKeyValueStore(),
);

/// What is set up. The token itself is not in here: it never leaves the store
/// and the connection.
final class AiServerSetup {
  const AiServerSetup({
    this.address,
    this.hasToken = false,
    this.hasConsent = false,
    this.modelName,
    this.contextTokens = defaultContextTokens,
    this.model,
  });

  final AiServerAddress? address;

  /// Whether a token is saved for [address].
  final bool hasToken;

  /// Whether the user agreed to send text to [address].
  final bool hasConsent;

  final String? modelName;
  final int contextTokens;

  /// Null when the address, the model or the consent is missing.
  final SummaryModel? model;

  AiServerSetup _withoutModel() => AiServerSetup(
    address: address,
    hasToken: hasToken,
    hasConsent: hasConsent,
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

  /// Cancelled when the server changes; everything that runs hangs on it.
  var _current = CancelToken();

  Future<void> _last = Future.value();

  /// Set when a withdrawal could not be written: the stored consent then
  /// counts for nothing until the user agrees again.
  var _withdrawn = false;

  @override
  Future<AiServerSetup> build() {
    _store = SecureAiServerStore(ref.watch(aiServerSecureStoreProvider));
    _settings = AiServerSettings(_store);
    _current = CancelToken();
    ref.onDispose(() => _current.cancel());
    return _load();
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
        await _store.writeModel(null);
        await _store.writeContextTokens(null);
      }
      await _settings.setAddress(typed);
      if (token.isNotEmpty) await _settings.setToken(token);
    });
  }

  Future<void> removeToken() => _change(() => _settings.setToken(''));

  /// The models of the saved server. Sends its token and no book text, so it
  /// needs no consent (D17). Fails with an [AiServerException].
  Future<List<String>> listModels({CancelToken? cancel}) async {
    await _last;
    final server = _current;
    final address = await _settings.address();
    if (address == null) {
      throw const AiServerException(AiServerFailure.invalidAddress);
    }
    final connect = ref.read(aiServerConnectorProvider);
    final connection = connect(address, await _settings.token());
    return connection.models(cancel: _either(server, cancel));
  }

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
    _withdrawn = false;
  });

  Future<void> withdrawConsent() => _change(() async {
    _withdrawn = true;
    await _store.writeConsent(null);
  });

  /// Removes all five values, the token first.
  Future<void> remove() => _change(() async {
    _withdrawn = true;
    await _settings.remove();
    await _store.writeModel(null);
    await _store.writeContextTokens(null);
  });

  Future<void> _change(Future<void> Function() write) {
    _drop();
    final done = _last.then((_) async {
      // The first read is over before anything is written, or its result
      // would replace the one of this change.
      await future.then<void>((_) {}, onError: (_) {});
      // A change before this one may have handed out a model again.
      _drop();
      try {
        await write();
      } finally {
        final read = await AsyncValue.guard(_load);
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
    final address = await _settings.address();
    if (address == null) return const AiServerSetup();
    final token = await _settings.token();
    final consent = _withdrawn ? null : await _settings.consent();
    final name = await _store.readModel();
    final contextTokens =
        await _store.readContextTokens() ?? defaultContextTokens;
    return AiServerSetup(
      address: address,
      hasToken: token != null,
      hasConsent: consent != null,
      modelName: name,
      contextTokens: contextTokens,
      model: name == null || consent == null
          ? null
          : _RevocableModel(
              ref
                  .read(aiServerConnectorProvider)(address, token)
                  .model(name, consent: consent, contextTokens: contextTokens),
              _current,
            ),
    );
  }
}

/// A model that stops for good when [_server] is cancelled.
final class _RevocableModel implements SummaryModel {
  const _RevocableModel(this._model, this._server);

  final SummaryModel _model;
  final CancelToken _server;

  @override
  String get name => _model.name;

  @override
  int get contextTokens => _model.contextTokens;

  @override
  Future<SummaryAnswer> answer({
    required String instruction,
    required String text,
    CancelToken? cancel,
  }) => _model.answer(
    instruction: instruction,
    text: text,
    cancel: _either(_server, cancel),
  );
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
