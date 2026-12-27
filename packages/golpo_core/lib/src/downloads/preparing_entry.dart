/// A download the plugin is still preparing, as the download queue keeps it
/// (add-librivox-debrid design D15, task 7.4).
///
/// The entry is an ordinary row of the `downloads` table in state
/// `preparing` (or, after a failure or the 30 minute cap,
/// `needsAttention`), with no files. Its `metadata_json` holds the last
/// kept detail as `{"preparing":{"provider":...,"progress":...,"stage":...}}`
/// (already validated by the plugin host; no URL, header or key) with the
/// host's own `figureSince` (since when the percent is the same), replaced
/// by the hand-off metadata when the files arrive. `enqueued_at` is the
/// moment of the first preparing answer and anchors the cap.
library;

import 'dart:convert';

import '../../acquisition/preparing_detail.dart';
import '../../library/db/tables.dart' show DownloadEntryState;
import 'download_book_source.dart' show downloadCoverUrlKey;
import 'download_models.dart';

/// The `needsAttention` reason of the 30 minute cap (design D15).
const prepareTooLongReason = 'prepare-too-long';

/// Reads and writes the kept detail in `metadata_json`.
abstract final class PreparingMetadata {
  /// The key of the object in `metadata_json`.
  static const key = 'preparing';

  /// The mirror of the plugin host's `maxPreparingProviderChars`: a longer
  /// stored label is dropped on read.
  static const maxProviderChars = 40;

  /// `metadata_json` for [detail] (and the plugin's public [coverUrl], which
  /// the hand-off asks the host's checked cover fetcher for); null when
  /// nothing is kept.
  static String? encode(
    PreparingDetail? detail, {
    Uri? coverUrl,
    DateTime? figureSince,
  }) {
    final kept = detail == null || detail.isEmpty ? null : detail;
    if (kept == null && coverUrl == null) return null;
    return jsonEncode({
      if (kept != null) key: _object(kept, figureSince),
      downloadCoverUrlKey: ?coverUrl?.toString(),
    });
  }

  static Map<String, Object?> _object(PreparingDetail d, DateTime? since) => {
    'provider': ?d.provider,
    'progress': ?d.progress,
    'stage': ?d.stage?.wireName,
    if (d.percent != null) _figureSinceKey: ?since?.toUtc().toIso8601String(),
  };

  static const _figureSinceKey = 'figureSince';

  /// [existing] with only the preparing detail (and its [figureSince])
  /// replaced by [detail] (the other members, the cover address, stay); null
  /// when nothing is left.
  static String? replaceDetail(
    String? existing,
    PreparingDetail? detail, {
    DateTime? figureSince,
  }) {
    Map<String, Object?> root = {};
    try {
      final decoded = existing == null ? null : jsonDecode(existing);
      if (decoded is Map<String, Object?>) root = {...decoded};
    } on Object {
      root = {};
    }
    root.remove(key);
    final kept = detail == null || detail.isEmpty ? null : detail;
    if (kept != null) root[key] = _object(kept, figureSince);
    return root.isEmpty ? null : jsonEncode(root);
  }

  /// Since when the kept percent is the same ([preparingFigureSince]), or
  /// null when the entry has none (no percent, or an older app wrote it).
  static DateTime? decodeFigureSince(String? metadataJson) {
    if (metadataJson == null) return null;
    try {
      final root = jsonDecode(metadataJson);
      final raw = root is Map ? root[key] : null;
      final text = raw is Map ? raw[_figureSinceKey] : null;
      return text is String ? DateTime.tryParse(text) : null;
    } on Object {
      return null;
    }
  }

  /// The cover address kept with the entry, or null.
  static Uri? decodeCoverUrl(String? metadataJson) {
    if (metadataJson == null) return null;
    try {
      final root = jsonDecode(metadataJson);
      final text = root is Map ? root[downloadCoverUrlKey] : null;
      return text is String ? Uri.tryParse(text) : null;
    } on Object {
      return null;
    }
  }

  /// The detail in [metadataJson], or null when there is none (or it is not
  /// what [encode] writes: a stored value is checked again, so a damaged
  /// row never shows odd text).
  static PreparingDetail? decode(String? metadataJson) {
    if (metadataJson == null) return null;
    try {
      final root = jsonDecode(metadataJson);
      if (root is! Map) return null;
      final raw = root[key];
      if (raw is! Map) return null;
      final provider = raw['provider'];
      final progress = raw['progress'];
      final detail = PreparingDetail(
        provider:
            provider is String &&
                provider.isNotEmpty &&
                provider.length <= maxProviderChars
            ? provider
            : null,
        progress: progress is num && progress >= 0 && progress <= 1
            ? progress.toDouble()
            : null,
        stage: PreparingStage.fromWireName(raw['stage']),
      );
      return detail.isEmpty ? null : detail;
    } on Object {
      return null;
    }
  }
}

/// One preparing (or stopped-while-preparing) entry.
final class PreparingEntry {
  const PreparingEntry({
    required this.entryId,
    required this.bookId,
    required this.pluginId,
    required this.itemId,
    required this.title,
    required this.state,
    required this.enqueuedAt,
    this.author,
    this.detail,
    this.figureSince,
    this.stateReason,
    this.attentionFix,
    this.hasFiles = false,
    this.coverUrl,
  });

  /// The preparing view of [entry] (any state; the caller picks).
  factory PreparingEntry.of(DownloadEntry entry, {bool hasFiles = false}) =>
      PreparingEntry(
        hasFiles: hasFiles,
        entryId: entry.id,
        bookId: entry.bookId,
        pluginId: entry.pluginId,
        itemId: entry.itemId,
        title: entry.title,
        author: entry.author,
        state: entry.state,
        enqueuedAt: entry.enqueuedAt,
        detail: PreparingMetadata.decode(entry.metadataJson),
        figureSince: PreparingMetadata.decodeFigureSince(entry.metadataJson),
        stateReason: entry.stateReason,
        attentionFix: entry.attentionFix,
      );

  final String entryId;
  final String bookId;
  final String pluginId;
  final String itemId;
  final String title;
  final String? author;

  /// `preparing`, `needsAttention` (no files) or, when an open entry of the
  /// title already has files, that entry's own state.
  final DownloadEntryState state;

  /// The first preparing answer; the 30 minute cap counts from here.
  final DateTime enqueuedAt;

  /// The last kept detail, or null.
  final PreparingDetail? detail;

  /// Since when the percent of [detail] is the same, or null.
  final DateTime? figureSince;
  final String? stateReason;
  final String? attentionFix;

  /// The plugin's public cover address, kept so a resumed download still
  /// hands it on.
  final Uri? coverUrl;

  /// Whether the entry has files (a real download that is not a preparing
  /// wait at all).
  final bool hasFiles;

  /// Whether this is still a preparing wait (polling), not a stopped one.
  bool get isPreparing => state == DownloadEntryState.preparing;
}
