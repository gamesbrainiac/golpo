/// Which AI sources there are and which one is in use, as the library database
/// remembers it (add-book-summaries design D22). What belongs to a source is in
/// the secure storage: `ai_server_store.dart`.
library;

import 'dart:convert';
import 'dart:math';

import 'package:golpo_core/golpo_core.dart';

/// The id of the source that the server set up before becomes. Always the same,
/// so that a move that was interrupted goes on where it was.
const firstAiSourceId = 'first';

/// A new id. Random, so that no id is ever used twice, not even after a
/// removal that left something behind.
String newAiSourceId() {
  final random = Random.secure();
  return [
    for (var i = 0; i < 16; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// What the library knows about one source. It names no server.
final class AiSourceEntry {
  const AiSourceEntry(
    this.id, {
    this.isWithdrawn = false,
    this.isPreparing = false,
    this.isRemoved = false,
  });

  final String id;

  /// Whether a consent that is still stored counts for nothing.
  final bool isWithdrawn;

  /// Whether "Prepare while charging" is on for it (design D11).
  final bool isPreparing;

  /// Whether nothing of it counts any more: the user removed it and something
  /// is left to delete, or it was never saved completely.
  final bool isRemoved;

  AiSourceEntry copyWith({
    bool? isWithdrawn,
    bool? isPreparing,
    bool? isRemoved,
  }) => AiSourceEntry(
    id,
    isWithdrawn: isWithdrawn ?? this.isWithdrawn,
    isPreparing: isPreparing ?? this.isPreparing,
    isRemoved: isRemoved ?? this.isRemoved,
  );
}

/// All sources in the order in which they were added. It is stored as one
/// value, so a change of it happens completely or not at all.
final class AiSourceList {
  const AiSourceList({
    this.entries = const [],
    this.inUse,
    this.hasBefore = false,
  });

  final List<AiSourceEntry> entries;

  /// The id of the one that all books use, or null.
  final String? inUse;

  /// Whether items of the one server set up before may be left in the secure
  /// storage. They were copied and count for nothing.
  final bool hasBefore;

  /// The source [id], or null when there is none or it is removed.
  AiSourceEntry? operator [](String? id) =>
      entries.where((e) => e.id == id && !e.isRemoved).firstOrNull;

  /// With [id] changed by [change]; the same list when there is none.
  AiSourceList changed(
    String id,
    AiSourceEntry Function(AiSourceEntry entry) change,
  ) => _with(entries: [for (final e in entries) e.id == id ? change(e) : e]);

  AiSourceList adding(AiSourceEntry entry) =>
      _with(entries: [...entries, entry]);

  AiSourceList using(String? id) =>
      AiSourceList(entries: entries, inUse: id, hasBefore: hasBefore);

  /// Nothing of [id] counts any more. When it was in use, none is.
  AiSourceList markingRemoved(String id) => changed(
    id,
    (e) => e.copyWith(isRemoved: true, isPreparing: false),
  ).using(inUse == id ? null : inUse);

  AiSourceList without(String id) => _with(
    entries: [
      for (final e in entries)
        if (e.id != id) e,
    ],
  ).using(inUse == id ? null : inUse);

  AiSourceList withoutBefore() => _with(hasBefore: false);

  AiSourceList _with({List<AiSourceEntry>? entries, bool? hasBefore}) =>
      AiSourceList(
        entries: entries ?? this.entries,
        inUse: inUse,
        hasBefore: hasBefore ?? this.hasBefore,
      );

  String toStored() => jsonEncode({
    'inUse': inUse,
    'sources': [
      for (final e in entries)
        {
          'id': e.id,
          if (e.isWithdrawn) 'withdrawn': true,
          if (e.isPreparing) 'prepare': true,
          if (e.isRemoved) 'removed': true,
        },
    ],
    if (hasBefore) 'before': true,
  });

  /// Reads what [toStored] wrote; null for anything else.
  static AiSourceList? fromStored(String? stored) {
    if (stored == null) return null;
    try {
      if (jsonDecode(stored)
          case {
                'inUse': final String? inUse,
                'sources': final List<Object?> sources,
              } &&
              final Map<String, Object?> all) {
        return AiSourceList(
          inUse: inUse,
          hasBefore: all['before'] == true,
          entries: [
            for (final source in sources)
              if (source
                  case {'id': final String id} &&
                      final Map<String, Object?> flags)
                AiSourceEntry(
                  id,
                  isWithdrawn: flags['withdrawn'] == true,
                  isPreparing: flags['prepare'] == true,
                  isRemoved: flags['removed'] == true,
                ),
          ],
        );
      }
    } on FormatException {
      // Damaged. The error quotes the text, so it stops here.
    }
    return null;
  }

  @override
  String toString() => 'AiSourceList(${entries.length})';
}

/// What the library database remembers about the values in the secure storage:
/// that this install wrote them, and the [AiSourceList]. It names no server,
/// and no backup takes it ([aiServerRecordSettingKey],
/// [aiSourcesSettingKey], [summariesAheadSettingKey]).
final class AiServerRecord {
  const AiServerRecord(this._settings);

  final SettingsStore _settings;

  static const _kept = 'kept';
  static const _withdrawn = 'withdrawn';

  /// Whether nothing is known yet. iOS keeps keychain items when the app is
  /// deleted, but not the library, so what is stored then is an earlier
  /// install's. The same rule as for a plugin without an install record.
  Future<bool> isFreshInstall() async =>
      await _settings.getString(aiServerRecordSettingKey) == null;

  /// Whether this install ever had to do with a server; now and after each
  /// change. While it is false nobody needs to look into the secure storage.
  Stream<bool> watchIsKnown() => _settings
      .watchString(aiServerRecordSettingKey)
      .map((value) => value != null)
      .distinct();

  Future<void> markKept() =>
      _settings.setString(aiServerRecordSettingKey, _kept);

  /// The sources; null when the list was never written, as before there were
  /// several, or is damaged.
  Future<AiSourceList?> read() async =>
      AiSourceList.fromStored(await _settings.getString(aiSourcesSettingKey));

  /// Whether the list was ever written.
  Future<bool> hasList() async =>
      await _settings.getString(aiSourcesSettingKey) != null;

  Future<void> write(AiSourceList list) =>
      _settings.setString(aiSourcesSettingKey, list.toStored());

  /// Changes the list. Only one change may run at a time.
  Future<void> update(AiSourceList Function(AiSourceList list) change) async =>
      write(change(await read() ?? const AiSourceList()));

  /// Whether "Prepare while charging" is on for the source in use (design
  /// D11); now and after each change. Off until the user turns it on.
  Stream<bool> watchPreparing() => _settings
      .watchString(aiSourcesSettingKey)
      .asyncMap(
        (stored) async => stored == null
            // Until the server set up before has become a source.
            ? await wasPreparing()
            : switch (AiSourceList.fromStored(stored)) {
                final list? => list[list.inUse]?.isPreparing ?? false,
                null => false,
              },
      )
      .distinct();

  /// The switch as it was before there were several sources.
  Future<bool> wasPreparing() async =>
      await _settings.getString(summariesAheadSettingKey) == 'true';

  /// The withdrawal as it was before there were several sources.
  Future<bool> wasWithdrawn() async =>
      await _settings.getString(aiServerRecordSettingKey) == _withdrawn;

  /// Forgets both: they are in the list now.
  Future<void> forgetBefore() async {
    await _settings.remove(summariesAheadSettingKey);
    await markKept();
  }
}

/// The name Golpo makes up for a source at [address]: the company, or the host
/// of a server of the user's own, with a number when it is among [taken].
String aiSourceNameFor(AiServerAddress address, Iterable<String> taken) {
  final name = _plainName(address);
  if (!taken.contains(name)) return name;
  var number = 2;
  while (taken.contains('$name ($number)')) {
    number++;
  }
  return '$name ($number)';
}

/// Whether [name] is one that Golpo made up for [address], and not the user.
bool isMadeUpAiSourceName(String name, AiServerAddress address) {
  final plain = _plainName(address);
  return name == plain ||
      name.startsWith(plain) &&
          RegExp(r'^ \(\d+\)$').hasMatch(name.substring(plain.length));
}

String _plainName(AiServerAddress address) =>
    AiCompany.forAddress(address)?.name ?? address.host;
