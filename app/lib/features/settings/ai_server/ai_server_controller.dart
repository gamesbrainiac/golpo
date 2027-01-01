/// The AI sources of the user as the app sees them, and the model that
/// summaries are made with (add-book-summaries design D3, D4, D14, D17 and
/// D22).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_connection.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo/features/settings/ai_server/ai_source_move.dart';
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

/// Whether "Prepare while charging" is on for the source in use; now and after
/// each change. It does not look into the secure storage.
final aiAheadProvider = StreamProvider<bool>((ref) async* {
  yield* (await ref.watch(aiServerRecordProvider.future)).watchPreparing();
});

/// One AI source as the screens see it (design D22). The token itself is not
/// in here: it never leaves the store and the connection.
final class AiSource {
  const AiSource({
    required this.id,
    required this.name,
    this.address,
    this.hasToken = false,
    this.hasConsent = false,
    this.isWithdrawalUnfinished = false,
    this.isRemovalUnfinished = false,
    this.isPreparing = false,
    this.modelName,
    this.contextTokens = defaultContextTokens,
  });

  /// Made by Golpo. Everything that is stored belongs to it.
  final String id;

  /// What it is called in the list; empty when that cannot be read any more.
  final String name;

  /// Null when it cannot be read any more.
  final AiServerAddress? address;

  /// Whether a token is saved for [address].
  final bool hasToken;

  /// Whether the user agreed to send text to [address] with this source.
  final bool hasConsent;

  /// Whether the user withdrew the consent but it could not be deleted. It
  /// counts for nothing; withdrawing again tries to delete it again.
  final bool isWithdrawalUnfinished;

  /// Whether the user removed it but something could not be deleted. Nothing of
  /// it counts; removing it again tries the rest.
  final bool isRemovalUnfinished;

  /// Whether "Prepare while charging" is on for it.
  final bool isPreparing;

  final String? modelName;
  final int contextTokens;

  AiSource _withdrawn() => AiSource(
    id: id,
    name: name,
    address: address,
    hasToken: hasToken,
    isWithdrawalUnfinished: isWithdrawalUnfinished || hasConsent,
    isRemovalUnfinished: isRemovalUnfinished,
    isPreparing: isPreparing,
    modelName: modelName,
    contextTokens: contextTokens,
  );

  AiSource _removed() =>
      AiSource(id: id, name: name, isRemovalUnfinished: true);

  /// Without the name and the model, so that none ends up in a log.
  @override
  String toString() => 'AiSource(hidden)';
}

/// What is set up: every source, and the one that all books use. What is asked
/// of it directly is asked of that one.
final class AiServerSetup {
  const AiServerSetup({this.sources = const [], this.inUse, this.model});

  /// In the order in which they were added.
  final List<AiSource> sources;

  /// Null when there is none, or when the user has removed the one in use and
  /// not chosen another.
  final AiSource? inUse;

  /// Null when the address, the model or the consent of [inUse] is missing.
  final SummaryModel? model;

  AiServerAddress? get address => inUse?.address;
  bool get hasToken => inUse?.hasToken ?? false;
  bool get hasConsent => inUse?.hasConsent ?? false;
  bool get isWithdrawalUnfinished => inUse?.isWithdrawalUnfinished ?? false;
  bool get isPreparing => inUse?.isPreparing ?? false;
  String? get modelName => inUse?.modelName;
  int get contextTokens => inUse?.contextTokens ?? defaultContextTokens;

  /// The source [id], or null.
  AiSource? sourceOf(String? id) =>
      sources.where((source) => source.id == id).firstOrNull;

  AiServerSetup _withoutModel() =>
      AiServerSetup(sources: sources, inUse: inUse);

  /// With what the user has withdrawn and removed since it was read.
  AiServerSetup _without({
    required Set<String> withdrawn,
    required Set<String> removed,
  }) {
    final now = [
      for (final source in sources)
        removed.contains(source.id)
            ? source._removed()
            : withdrawn.contains(source.id)
            ? source._withdrawn()
            : source,
    ];
    return AiServerSetup(
      sources: now,
      inUse: now
          .where((s) => s.id == inUse?.id && !s.isRemovalUnfinished)
          .firstOrNull,
    );
  }
}

/// See [AiServerController].
final aiServerProvider =
    AsyncNotifierProvider<AiServerController, AiServerSetup>(
      AiServerController.new,
    );

/// The model of the source in use, or null when anything is missing: the
/// address, the model, the consent, or for a moment while they are read or
/// changed.
///
/// Ask for it anew before each part of a longer text. After any change to the
/// source in use, and after another one is chosen, a model that was handed out earlier is dead: what it was doing fails
/// with [AiServerFailure.cancelled], and so does everything asked of it later.
/// To ask the user for the consent first, use `summaryModelAfterConsent`.
final summaryModelProvider = Provider<SummaryModel?>(
  (ref) => ref.watch(aiServerProvider).value?.model,
);

/// Reads and changes the AI sources, and which one is in use.
///
/// Every change of the source in use, and choosing another, ends what is
/// running and drops the model that was handed out, before the first value is
/// written. A change of another source leaves both alone. Changes run one
/// after the other. They fail with an [AiServerException] for something that
/// cannot be used (then nothing has changed) and with a [SecureStoreException]
/// when the storage of the device fails; neither quotes a value.
///
/// What is stored is read and written only by the id of its source
/// ([_storeOf]), so nothing of one source is ever used for another.
class AiServerController extends AsyncNotifier<AiServerSetup> {
  late SecureKeyValueStore _secure;
  late Future<AiServerRecord> _record;
  late LocalNetworkAccess _access;
  late HostResolver _resolver;

  /// By source: cancelled when it changes, is removed or is no longer the one
  /// in use. Everything that runs with it hangs on it.
  final _tokens = <String, CancelToken>{};

  /// The model of the source in use and the token it hangs on.
  (CancelToken, SummaryModel)? _handedOut;

  Future<void> _last = Future.value();

  /// How many changes have not ended.
  var _changes = 0;

  /// The sources whose consent the user withdrew and has not given since. The
  /// record says the same after a restart; this holds even when the record
  /// cannot be written.
  final _withdrawn = <String>{};

  /// The same for the sources that the user removed.
  final _removed = <String>{};

  /// See [_ready].
  Future<void>? _prepared;

  @override
  Future<AiServerSetup> build() {
    _secure = ref.watch(aiServerSecureStoreProvider);
    _prepared = null;
    _handedOut = null;
    _record = ref.watch(aiServerRecordProvider.future);
    _access = ref.watch(localNetworkAccessProvider);
    _resolver = ref.watch(aiServerResolverProvider);
    ref.onDispose(() {
      for (final token in _tokens.values) {
        token.cancel();
      }
      _tokens.clear();
    });
    return _load();
  }

  SecureAiServerStore _storeOf(String id) => SecureAiServerStore(_secure, id);
  AiServerSettings _settingsOf(String id) => AiServerSettings(_storeOf(id));
  CancelToken _tokenOf(String id) => _tokens.putIfAbsent(id, CancelToken.new);
  Future<AiSourceKeeper> get _keeper async =>
      AiSourceKeeper(_secure, await _record);

  /// Gets the storage ready before anything is read, sent or written
  /// ([AiSourceKeeper.prepare]). While that fails nothing can be used or saved.
  Future<void> _ready() => _prepared ??= _keeper
      .then((keeper) => keeper.prepare())
      .onError((Object error, StackTrace trace) {
        _prepared = null;
        Error.throwWithStackTrace(error, trace);
      });

  /// Fails when the source [id] is gone, so that nothing is stored for it that
  /// nobody would delete.
  Future<void> _checkIsThere(String id) async {
    if (_removed.contains(id) || (await (await _record).read())?[id] == null) {
      throw const AiServerException(AiServerFailure.cancelled);
    }
  }

  /// Saves the address [typed] for the source [id], or for a new one when it is
  /// null, and gives the id. A new one is in use only when it is the only one.
  ///
  /// For a source that is there another scheme, host or port removes its token,
  /// consent, model and context size. [token], when it is not empty, is saved
  /// for the new address.
  Future<String> saveServer(
    String? id,
    String typed, {
    String token = '',
  }) async {
    // Both are checked before anything changes.
    final next = AiServerAddress.parse(typed);
    if (token.isNotEmpty) AiServerToken.parse(token, next);
    if (id == null) return _add(typed, token);
    if (token.isEmpty && state.value?.sourceOf(id)?.address == next) return id;
    await _change(id, () async {
      await _checkIsThere(id);
      final store = _storeOf(id);
      final settings = _settingsOf(id);
      final record = await _record;
      final before = await settings.address();
      final name = await store.readName();
      final keepsName =
          name != null &&
          (before == null ||
              before.origin == next.origin ||
              !isMadeUpAiSourceName(name, before));
      if (before?.origin != next.origin) {
        // First: while it cannot be turned off, no other server is saved.
        await record.update(
          (list) => list.changed(id, (e) => e.copyWith(isPreparing: false)),
        );
        await store.writeModel(null);
        await store.writeContextTokens(null);
        await store.writeReached(null);
      }
      // Before the address: broken off in between, the source has no name and
      // is shown with one that fits its address, never with the one before.
      if (!keepsName) await store.writeName(null);
      await settings.setAddress(typed);
      if (token.isNotEmpty) await settings.setToken(token);
      // The old copy of the token before goes too.
      await (await _keeper).deleteBefore();
      if (!keepsName) {
        await store.writeName(aiSourceNameFor(next, await _namesBut(id)));
      }
    });
    return id;
  }

  Future<String> _add(String typed, String token) async {
    final id = newAiSourceId();
    await _change(id, () async {
      final record = await _record;
      // On the list before anything is stored, and counting for nothing until
      // everything is: so no key is ever left that no list knows of.
      await record.update(
        (list) => list.adding(AiSourceEntry(id, isRemoved: true)),
      );
      try {
        final settings = _settingsOf(id);
        final address = await settings.setAddress(typed);
        if (token.isNotEmpty) await settings.setToken(token);
        await _storeOf(id)
            .writeName(aiSourceNameFor(address, await _namesBut(id)));
        await record.update((list) {
          final isOnly = list.entries.every((e) => e.id == id || e.isRemoved);
          final added = list.changed(id, (e) => e.copyWith(isRemoved: false));
          return isOnly ? added.using(id) : added;
        });
      } on Object {
        try {
          await (await _keeper).delete(id);
        } on Object {
          // It stays on the list as one to remove.
        }
        rethrow;
      }
    });
    return id;
  }

  /// The names of all sources but [id].
  Future<List<String>> _namesBut(String id) async => [
    for (final entry
        in (await (await _record).read())?.entries ?? const <AiSourceEntry>[])
      if (entry.id != id) ?await _storeOf(entry.id).readName(),
  ];

  /// Makes [id] the source of all books. What the one before is doing ends.
  /// Asks for nothing: the consent is asked for before the next request.
  Future<void> use(String id) async {
    // While another choice is being written, the state is not the last word.
    if (_changes == 0 && id == state.value?.inUse?.id) return;
    await _change(null, () async {
      await _checkIsThere(id);
      await (await _record).update((list) => list.using(id));
    });
  }

  /// Calls [id] [name]; an empty name is one that Golpo makes up.
  Future<void> rename(String id, String name) => _change(id, () async {
    await _checkIsThere(id);
    final address = await _settingsOf(id).address();
    await _storeOf(id).writeName(
      name.isEmpty && address != null
          ? aiSourceNameFor(address, await _namesBut(id))
          : name,
    );
  }, ends: false);

  Future<void> removeToken(String id) => _change(id, () async {
    await _checkIsThere(id);
    await _settingsOf(id).setToken('');
    await (await _keeper).deleteBefore();
  });

  /// The models of the source [id]. Sends its token and no book text, so it
  /// needs no consent (D17). Fails with an [AiServerException].
  Future<List<String>> listModels(String id, {CancelToken? cancel}) async {
    await _ready();
    await _last;
    // At once: a change that begins from here on ends this.
    final source = _tokenOf(id);
    await _checkIsThere(id);
    final settings = _settingsOf(id);
    final address = await settings.address();
    if (address == null) {
      throw const AiServerException(AiServerFailure.invalidAddress);
    }
    final connect = ref.read(aiServerConnectorProvider);
    final connection = connect(address, await settings.token());
    final either = _either(source, cancel);
    final names = await _reasoned(
      address,
      () => connection.models(cancel: either),
      either,
      retry: true,
    );
    unawaited(_noteReached(id, address));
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

  Future<void> chooseModel(String id, String name) async {
    if (name == state.value?.sourceOf(id)?.modelName) return;
    await _change(id, () async {
      await _checkIsThere(id);
      await _storeOf(id).writeModel(name);
    });
  }

  Future<void> chooseContextTokens(String id, int tokens) async {
    if (tokens == state.value?.sourceOf(id)?.contextTokens) return;
    await _change(id, () async {
      await _checkIsThere(id);
      await _storeOf(id).writeContextTokens(tokens);
    });
  }

  /// Turns "Prepare while charging" of [id] on or off. A request that is
  /// running is finished (design D14).
  Future<void> setPreparing(String id, {required bool on}) =>
      _change(id, () async {
        await _checkIsThere(id);
        await (await _record).update(
          (list) => list.changed(id, (e) => e.copyWith(isPreparing: on)),
        );
      }, ends: false);

  /// The user agreed to send text with the source [id] to [shown], the address
  /// the question named.
  Future<void> giveConsent(String id, AiServerAddress shown) =>
      _change(id, () async {
        await _checkIsThere(id);
        await _settingsOf(id).giveConsent(shown);
        await (await _record).update(
          (list) => list.changed(id, (e) => e.copyWith(isWithdrawn: false)),
        );
        _withdrawn.remove(id);
      });

  /// From here on the stored consent of [id] counts for nothing, also when
  /// deleting it fails and the app starts again; see
  /// [AiSource.isWithdrawalUnfinished].
  Future<void> withdrawConsent(String id) => _change(id, () async {
    _withdrawn.add(id);
    try {
      await (await _record).update(
        (list) => list.changed(id, (e) => e.copyWith(isWithdrawn: true)),
      );
    } on Object {
      // Deleting the consent is what counts, and is tried in any case. Only
      // when both storages fail does nothing outlive a restart; the user has
      // then been told that the withdrawal failed.
    }
    await _storeOf(id).writeConsent(null);
  });

  /// Removes everything of the source [id], its token first. From here on
  /// nothing of it counts, also when deleting fails; see
  /// [AiSource.isRemovalUnfinished]. When it was in use, none is.
  Future<void> remove(String id) => _change(id, () async {
    _removed.add(id);
    try {
      await (await _record).update((list) => list.markingRemoved(id));
    } on Object {
      // Deleting the token counts more, as with a withdrawal.
    }
    await (await _keeper).delete(id);
  });

  /// Whether a request to the source in use now brings up no question of the
  /// system about the home network. For work that nobody waits for; one that
  /// the user asks for explains the question instead (`askForLocalNetwork`).
  ///
  /// iOS asks at the first connection and does not say whether it has asked,
  /// so there the server must have been reached before, and in the home
  /// network when it is there now.
  Future<bool> canConnectWithoutQuestion() async {
    final source = state.value?.inUse;
    final address = source?.address;
    if (source == null || address == null) return false;
    final status = await _access.status();
    if (status == LocalNetworkStatus.allowed ||
        status == LocalNetworkStatus.unknown) {
      return true;
    }
    final reached = status == LocalNetworkStatus.askedOnConnect
        ? await _storeOf(source.id).readReached()
        : AiServerReached.elsewhere;
    if (reached != AiServerReached.elsewhere) return reached != null;
    return !(await homeHostOf(address, _resolver)).maybeHome;
  }

  /// Remembers for [canConnectWithoutQuestion] that the source [id] has
  /// answered at [address].
  Future<void> _noteReached(String id, AiServerAddress address) async {
    try {
      final store = _storeOf(id);
      if (await _access.status() != LocalNetworkStatus.askedOnConnect) return;
      if (await store.readReached() == AiServerReached.home) return;
      final (:maybeHome, :host) = await homeHostOf(address, _resolver);
      if (maybeHome && host == null) return;
      final where = maybeHome
          ? AiServerReached.home
          : AiServerReached.elsewhere;
      // In turn with the changes: it may have another address by now, or be
      // gone.
      final done = _last.then((_) async {
        await _checkIsThere(id);
        final now = await _settingsOf(id).address();
        if (now?.origin != address.origin) return;
        await store.writeReached(where);
      });
      _last = done.then<void>((_) {}, onError: (_) {});
      await done;
    } on Object {
      // Nothing is made ahead of time then; what the user asked for is done.
    }
  }

  /// Runs [write] when the changes before it are over, and reads everything
  /// again. What runs with the source [id], or with the one in use when that is
  /// null, [ends] at once.
  Future<void> _change(
    String? id,
    Future<void> Function() write, {
    bool ends = true,
  }) {
    _changes++;
    if (ends) _drop(id);
    final done = _last
        .then((_) async {
          // The first read is over before anything is written, or its result
          // would replace the one of this change.
          await future.then<void>((_) {}, onError: (_) {});
          // A change before this one may have handed out a model again.
          if (ends) _drop(id);
          final before = state.value;
          try {
            await _ready();
            await write();
          } finally {
            var read = await AsyncValue.guard(_load);
            // A storage that cannot even be read must not hide the way to try the
            // withdrawal or the removal again.
            if (read.hasError &&
                before != null &&
                (_withdrawn.isNotEmpty || _removed.isNotEmpty)) {
              read = AsyncData(
                before._without(withdrawn: _withdrawn, removed: _removed),
              );
            }
            if (ref.mounted) state = read;
          }
        })
        .whenComplete(() => _changes--);
    _last = done.then<void>((_) {}, onError: (_) {});
    return done;
  }

  /// Ends what is running with the source [id], null for the one in use, and
  /// takes its model back.
  void _drop(String? id) {
    final setup = state.value;
    final inUse = setup?.inUse?.id;
    final source = id ?? inUse;
    if (source == null) return;
    _tokens.remove(source)?.cancel();
    if (setup?.model != null && source == inUse) {
      state = AsyncData(setup!._withoutModel());
    }
  }

  Future<AiServerSetup> _load() async {
    await _ready();
    final list = await (await _record).read() ?? const AiSourceList();
    final names = {
      for (final entry in list.entries)
        entry.id: await _storeOf(entry.id).readName() ?? '',
    };
    final sources = <AiSource>[];
    for (final entry in list.entries) {
      final source = await _read(entry, names);
      names[entry.id] = source.name;
      sources.add(source);
    }
    final inUse = sources
        .where((s) => s.id == list.inUse && !s.isRemovalUnfinished)
        .firstOrNull;
    return AiServerSetup(
      sources: sources,
      inUse: inUse,
      model: inUse == null ? null : await _modelOf(inUse),
    );
  }

  /// [names] are those of all sources, empty where none is stored.
  Future<AiSource> _read(AiSourceEntry entry, Map<String, String> names) async {
    final store = _storeOf(entry.id);
    final name = names[entry.id] ?? '';
    if (entry.isRemoved || _removed.contains(entry.id)) {
      // Its key is not even read.
      return AiSource(id: entry.id, name: name, isRemovalUnfinished: true);
    }
    final settings = _settingsOf(entry.id);
    final address = await settings.address();
    final consent = await settings.consent();
    final isWithdrawn = entry.isWithdrawn || _withdrawn.contains(entry.id);
    return AiSource(
      id: entry.id,
      name: name.isEmpty && address != null
          ? aiSourceNameFor(address, names.values)
          : name,
      address: address,
      hasToken: await settings.token() != null,
      hasConsent: consent != null && !isWithdrawn,
      isWithdrawalUnfinished: consent != null && isWithdrawn,
      isPreparing: entry.isPreparing,
      modelName: address == null ? null : await store.readModel(),
      contextTokens: await store.readContextTokens() ?? defaultContextTokens,
    );
  }

  /// The model of [source], the one in use. The same as before when nothing of
  /// the source has changed.
  Future<SummaryModel?> _modelOf(AiSource source) async {
    final AiSource(:id, :address, modelName: name, :contextTokens) = source;
    if (address == null || name == null || !source.hasConsent) return null;
    final current = _tokenOf(id);
    if (_handedOut case (final token, final model)? when token == current) {
      return model;
    }
    final settings = _settingsOf(id);
    final consent = await settings.consent();
    if (consent == null) return null;
    final model = _RevocableModel(
      ref
          .read(aiServerConnectorProvider)(address, await settings.token())
          .model(name, consent: consent, contextTokens: contextTokens),
      current,
      (ask, cancel) async {
        final answer = await _reasoned(address, ask, cancel);
        unawaited(_noteReached(id, address));
        return answer;
      },
    );
    _handedOut = (current, model);
    return model;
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
