/// TEST SUPPORT ONLY. Fakes for the acquisition interfaces
/// (`import 'package:golpo_core/acquisition/testing.dart';`). Not exported
/// from `golpo_core.dart`; production code must not import it.
library;

import 'dart:async';

import '../library/db/tables.dart' show DownloadEntryState, DownloadKind;
import '../playback/clock.dart';
import '../src/downloads/downloads.dart';
import '../src/plugins/contracts/download_descriptor.dart';
import '../src/search/cancel_token.dart';
import 'acquisition_controller.dart' show ApprovalRedeemed;
import 'acquisition_ports.dart';
import 'cost_authority.dart';
import 'download_start.dart';
import 'preparing_detail.dart';
import 'preparing_entries.dart';

export 'in_memory_audit_store.dart';

/// A scripted [DetailsPort]: [handler] answers every fetch.
final class FakeDetailsPort implements DetailsPort {
  FakeDetailsPort(this.handler);

  FakeDetailsPort.returning(AcquisitionDetails details)
    : handler = ((_, _) async => details);

  FakeDetailsPort.failing(Object error)
    : handler = ((_, _) async => throw error);

  Future<AcquisitionDetails> Function(PluginTitle, CancelToken) handler;
  int calls = 0;
  final tokens = <CancelToken>[];

  @override
  Future<AcquisitionDetails> fetch(PluginTitle title, CancelToken cancel) {
    calls++;
    tokens.add(cancel);
    return handler(title, cancel);
  }
}

/// A scripted [AccountPort]; a successful refresh remembers the balance.
final class FakeAccountPort implements AccountPort {
  FakeAccountPort(this.handler, {this._known});

  FakeAccountPort.returning(AccountSnapshot snapshot, {this._known})
    : handler = ((_, _) async => snapshot);

  FakeAccountPort.failing(Object error, {this._known})
    : handler = ((_, _) async => throw error);

  Future<AccountSnapshot> Function(PluginTitle, CancelToken) handler;
  KnownBalance? _known;
  int calls = 0;
  final tokens = <CancelToken>[];

  @override
  Future<AccountSnapshot> refresh(PluginTitle title, CancelToken cancel) async {
    calls++;
    tokens.add(cancel);
    final snapshot = await handler(title, cancel);
    final balance = snapshot.account.balance;
    if (balance != null) {
      _known = KnownBalance(credits: balance, updatedAt: snapshot.updatedAt);
    }
    return snapshot;
  }

  @override
  KnownBalance? lastKnown(String pluginId) => _known;
}

/// A [LibraryLookup] over a set of source ids.
final class FakeLibraryLookup implements LibraryLookup {
  FakeLibraryLookup([Set<String>? sourceIds]) : sourceIds = sourceIds ?? {};

  final Set<String> sourceIds;

  @override
  Future<bool> contains(PluginTitle title) async =>
      sourceIds.contains(title.sourceId);
}

/// A [ConnectivityPort] a test flips.
final class FakeConnectivity implements ConnectivityPort {
  FakeConnectivity({this.isOnline = true});

  @override
  bool isOnline;
}

/// A [PluginGenerationPort] the test raises.
final class FakePluginGenerations implements PluginGenerationPort {
  final _current = <String, PluginGeneration>{};
  final _changes = StreamController<String>.broadcast();

  @override
  Stream<String> get generationChanges => _changes.stream;

  @override
  PluginGeneration generationOf(String pluginId) =>
      _current[pluginId] ??
      const PluginGeneration(0, PluginGenerationCause.availability);

  void raise(String pluginId, PluginGenerationCause cause) {
    _current[pluginId] = PluginGeneration(
      generationOf(pluginId).number + 1,
      cause,
    );
    _changes.add(pluginId);
  }
}

/// One `acquire` call a [FakeAcquirePort] received.
final class FakeAcquireCall {
  const FakeAcquireCall(this.title, this.credits, this.token);

  final PluginTitle title;
  final int credits;

  /// The token the plugin would receive as its `acquire` token parameter.
  final String token;
}

/// A scripted [AcquirePort] that behaves like the host adapter's gate: an
/// approval presented a second time, or for another plugin, title or cost,
/// is refused as not sent and [handler] is not asked. [calls] lists what
/// reached the "plugin".
final class FakeAcquirePort implements AcquirePort {
  FakeAcquirePort(this.handler, {this.generations});

  FakeAcquirePort.answering(AcquireAnswer answer, {this.generations})
    : handler = ((_) async => answer);

  Future<AcquireAnswer> Function(FakeAcquireCall call) handler;
  final calls = <FakeAcquireCall>[];

  /// When given, an approval of an earlier generation is refused too.
  final PluginGenerationPort? generations;
  final refusals = <String>[];

  @override
  Future<AcquireAnswer> acquire(
    PluginTitle title,
    int credits,
    ApprovalRedeemed approval,
  ) async {
    final String? refusal;
    if (!approval.claim()) {
      refusal = 'spent';
    } else if (title.pluginId != approval.pluginId) {
      refusal = 'other-plugin';
    } else if (title.sourceId != approval.sourceId) {
      refusal = 'other-book';
    } else if (credits != approval.credits) {
      refusal = 'cost-changed';
    } else {
      final now = generations?.generationOf(title.pluginId);
      refusal = now == null || now.number == approval.pluginGeneration
          ? null
          : now.cause.wireName;
    }
    if (refusal != null) {
      refusals.add(refusal);
      return AcquireNotSent('confirmation-refused', reason: refusal);
    }
    final call = FakeAcquireCall(title, credits, approval.token);
    calls.add(call);
    return handler(call);
  }
}

/// A scripted [EntitlementPort].
final class FakeEntitlementPort implements EntitlementPort {
  FakeEntitlementPort(this.handler);

  FakeEntitlementPort.answering(EntitlementAnswer answer)
    : handler = ((_) async => answer);

  Future<EntitlementAnswer> Function(PluginTitle title) handler;
  final calls = <PluginTitle>[];

  @override
  Future<EntitlementAnswer> verify(PluginTitle title, CancelToken cancel) {
    calls.add(title);
    return handler(title);
  }
}

/// A scripted [SignInPort]. [calls] counts started sign-ins.
final class FakeSignInPort implements SignInPort {
  FakeSignInPort([this.handler]);

  Future<SignInResult> Function(PluginTitle title)? handler;
  int calls = 0;

  @override
  Future<SignInResult> signIn(PluginTitle title) {
    calls++;
    return handler?.call(title) ?? Future.value(const SignInSucceeded());
  }
}

/// A scripted [DownloadDescriptorPort]; [calls] counts `getDownload` calls.
final class FakeDownloadDescriptorPort implements DownloadDescriptorPort {
  FakeDownloadDescriptorPort(this.handler);

  FakeDownloadDescriptorPort.returning(DownloadDescriptor descriptor)
    : handler = ((_) async => StartDescriptorFetched(descriptor));

  Future<StartDescriptorResult> Function(PluginTitle title) handler;
  int calls = 0;

  @override
  Future<StartDescriptorResult> fetch(PluginTitle title, CancelToken cancel) {
    calls++;
    return handler(title);
  }
}

/// A fake download manager: one open entry per (plugin, item), merged like
/// the real one; limits are checked like the real one. [requests] lists
/// every request received; [entries] the entries it holds.
final class FakeDownloadSink implements DownloadEnqueueSink {
  /// Throws once per entry of this list before accepting (a crash).
  final List<Object> failures = [];
  final requests = <DownloadRequest>[];
  final entries = <DownloadEntry>[];
  int _n = 0;

  @override
  Future<EnqueueOutcome> enqueue(DownloadRequest request) async {
    requests.add(request);
    if (failures.isNotEmpty) throw failures.removeAt(0);
    final violation = checkDownloadDescriptor(request.descriptor);
    if (violation != null) return EnqueueRejected(violation);
    for (final e in entries) {
      if (e.pluginId == request.pluginId && e.itemId == request.itemId) {
        return EnqueueMerged(e);
      }
    }
    _n++;
    final entry = DownloadEntry(
      id: 'entry-$_n',
      kind: DownloadKind.audiobook,
      bookId: 'book-$_n',
      pluginId: request.pluginId,
      itemId: request.itemId,
      title: request.title,
      author: request.author,
      state: DownloadEntryState.queued,
      queueOrder: _n,
      cellularOnce: false,
      metadataJson: request.metadataJson,
      enqueuedAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    entries.add(entry);
    return EnqueueAccepted(DownloadRecord(entry, const []));
  }
}

/// A [DownloadKeyWriter] that records (book id, plugin id) and can fail.
final class FakeKeyWriter implements DownloadKeyWriter {
  final saved = <(String, String)>[];
  final failures = <Object>[];

  @override
  Future<void> save(
    String bookId,
    PluginTitle title,
    DownloadDescriptor descriptor,
  ) async {
    if (failures.isNotEmpty) throw failures.removeAt(0);
    saved.add((bookId, title.pluginId));
  }
}

/// An in-memory [PreparingEntries]: the preparing entries of a download
/// queue without a database, for widget tests. [queue] lists every entry it
/// holds in queue order; [changes] fires (synchronously) after every change,
/// like the manager's. Cancel from a screen is [remove].
final class InMemoryPreparingEntries implements PreparingEntries {
  InMemoryPreparingEntries({this.clock = const SystemClock()});

  /// Stamps `updated_at` and the restart time.
  final Clock clock;

  final _entries = <DownloadEntry>[];
  final _files = <String, int>{};
  final _changes = StreamController<void>.broadcast(sync: true);
  int _n = 0;

  /// The entries, in queue order (a copy).
  List<DownloadEntry> get queue => List.unmodifiable(_entries);

  /// Files an attached entry got, by entry id.
  Map<String, int> get fileCounts => Map.unmodifiable(_files);

  @override
  Stream<void> get changes => _changes.stream;

  int _index(String entryId) => _entries.indexWhere((e) => e.id == entryId);

  PreparingEntry _view(DownloadEntry e) =>
      PreparingEntry.of(e, hasFiles: _files.containsKey(e.id));

  void _replace(
    int i, {
    DownloadEntryState? state,
    Patch<String>? reason,
    Patch<String>? fix,
    Patch<String>? metadata,
    DateTime? enqueuedAt,
  }) {
    final e = _entries[i];
    _entries[i] = DownloadEntry(
      id: e.id,
      kind: e.kind,
      bookId: e.bookId,
      pluginId: e.pluginId,
      itemId: e.itemId,
      title: e.title,
      author: e.author,
      state: state ?? e.state,
      stateReason: reason == null ? e.stateReason : reason.value,
      attentionFix: fix == null ? e.attentionFix : fix.value,
      queueOrder: e.queueOrder,
      cellularOnce: false,
      metadataJson: metadata == null ? e.metadataJson : metadata.value,
      enqueuedAt: enqueuedAt ?? e.enqueuedAt,
      updatedAt: clock.now(),
    );
    _changes.add(null);
  }

  @override
  Future<PreparingEntry?> openEntryOf(PluginTitle title) async {
    for (final e in _entries) {
      if (e.pluginId == title.pluginId &&
          e.itemId == title.sourceId &&
          e.state != DownloadEntryState.finished) {
        return _view(e);
      }
    }
    return null;
  }

  @override
  Future<List<PreparingEntry>> preparing() async => [
    for (final e in _entries)
      if (e.state == DownloadEntryState.preparing) _view(e),
  ];

  @override
  Future<PreparingEntry> begin(
    PluginTitle title, {
    required String bookTitle,
    String? author,
    PreparingDetail? detail,
    Uri? coverUrl,
    required DateTime at,
  }) async {
    final open = await openEntryOf(title);
    if (open != null) return open;
    _n++;
    _entries.add(
      DownloadEntry(
        id: 'prep-$_n',
        kind: DownloadKind.audiobook,
        bookId: 'prep-book-$_n',
        pluginId: title.pluginId,
        itemId: title.sourceId,
        title: bookTitle,
        author: author,
        state: DownloadEntryState.preparing,
        queueOrder: _n,
        cellularOnce: false,
        metadataJson: PreparingMetadata.encode(
          detail,
          coverUrl: coverUrl,
          figureSince: at,
        ),
        enqueuedAt: at,
        updatedAt: clock.now(),
      ),
    );
    _changes.add(null);
    return _view(_entries.last);
  }

  @override
  Future<bool> update(
    String entryId,
    PreparingDetail? detail, {
    DateTime? figureSince,
  }) async {
    final i = _index(entryId);
    if (i < 0 || _entries[i].state != DownloadEntryState.preparing) {
      return false;
    }
    _replace(
      i,
      metadata: Patch.set(
        PreparingMetadata.replaceDetail(
          _entries[i].metadataJson,
          detail,
          figureSince: figureSince,
        ),
      ),
    );
    return true;
  }

  @override
  Future<EnqueueOutcome?> attach(
    String entryId,
    DownloadRequest request,
  ) async {
    final i = _index(entryId);
    if (i < 0 || _entries[i].state != DownloadEntryState.preparing) {
      return null;
    }
    final violation = checkDownloadDescriptor(request.descriptor);
    if (violation != null) {
      _entries.removeAt(i);
      _changes.add(null);
      return EnqueueRejected(violation);
    }
    _files[entryId] = request.descriptor.files.length;
    _replace(
      i,
      state: DownloadEntryState.queued,
      reason: const Patch.set(null),
      fix: const Patch.set(null),
      metadata: Patch.set(request.metadataJson),
    );
    return EnqueueAccepted(DownloadRecord(_entries[i], const []));
  }

  @override
  Future<bool> fail(
    String entryId, {
    required String reason,
    required String fix,
  }) async {
    final i = _index(entryId);
    if (i < 0 || _entries[i].state != DownloadEntryState.preparing) {
      return false;
    }
    _replace(
      i,
      state: DownloadEntryState.needsAttention,
      reason: Patch.set(reason),
      fix: Patch.set(fix),
    );
    return true;
  }

  @override
  Future<bool> restart(String entryId, {required DateTime at}) async {
    final i = _index(entryId);
    if (i < 0 ||
        _files.containsKey(entryId) ||
        _entries[i].state != DownloadEntryState.needsAttention) {
      return false;
    }
    _replace(
      i,
      state: DownloadEntryState.preparing,
      reason: const Patch.set(null),
      fix: const Patch.set(null),
      enqueuedAt: at,
    );
    return true;
  }

  @override
  Future<bool> remove(String entryId) async {
    final i = _index(entryId);
    if (i < 0 || _files.containsKey(entryId)) return false;
    _entries.removeAt(i);
    _changes.add(null);
    return true;
  }
}
