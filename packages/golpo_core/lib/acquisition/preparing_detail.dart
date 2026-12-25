/// The validated preparing detail of a still-preparing `getDownload` answer
/// (host API 1.2; add-librivox-debrid design D15).
///
/// A plugin may name where its files are being prepared and how far that
/// is. The plugin host's gateway keeps each member only when it passes the
/// design's rules (`keepPreparingDetail` in golpo_plugin_host): by the time
/// a [PreparingDetail] exists, [provider] equals one of the plugin's own
/// manifest option labels, [progress] is a finite fraction in 0..1 and
/// [stage] is one of three words. It is still plugin-chosen: it may only
/// fill a slot of a fixed host sentence (never rich text, a link, a
/// notification or a log entry).
library;

/// How far the provider is, as the plugin reports it. A closed set: any
/// other word is dropped by the host.
enum PreparingStage {
  /// Accepted by the provider, nothing moving yet.
  queued('queued'),

  /// The provider is fetching the files.
  fetching('fetching'),

  /// Fetched; the provider is copying them to its storage.
  finalising('finalising');

  const PreparingStage(this.wireName);

  /// The word of the contract (`preparing.stage`).
  final String wireName;

  /// The stage named [name] exactly, or null.
  static PreparingStage? fromWireName(Object? name) {
    for (final s in values) {
      if (s.wireName == name) return s;
    }
    return null;
  }
}

/// What the host kept of a `preparing` detail: every member optional, each
/// already validated. Immutable; equal when all members are equal.
final class PreparingDetail {
  /// Use only with validated values; the gateway is the one producer for
  /// plugin answers. Asserts the invariants in debug builds.
  const PreparingDetail({this.provider, this.progress, this.stage})
    : assert(
        progress == null || (progress >= 0 && progress <= 1),
        'progress must be in 0..1',
      );

  /// Where the files are being prepared: a manifest option label of the
  /// plugin (for LibriVox "TorBox" or "Premiumize"), or null.
  final String? provider;

  /// The provider's own fraction done, 0..1, or null when unknown.
  final double? progress;

  /// The provider's stage, or null when unknown.
  final PreparingStage? stage;

  /// Whether nothing was kept (the host then shows its fallback sentence).
  bool get isEmpty => provider == null && progress == null && stage == null;

  /// [progress] as the whole percent a screen shows: rounded down and at
  /// most 99, so a still-preparing download never shows 100% (design D15).
  /// Null when the progress is unknown.
  int? get percent {
    final p = progress;
    if (p == null) return null;
    final n = (p * 100).floor();
    return n > 99 ? 99 : n;
  }

  @override
  bool operator ==(Object other) =>
      other is PreparingDetail &&
      other.provider == provider &&
      other.progress == progress &&
      other.stage == stage;

  @override
  int get hashCode => Object.hash(provider, progress, stage);

  /// Debug text with member presence only: the provider label is never
  /// written out, so a stray print or log line cannot carry plugin text.
  @override
  String toString() =>
      'PreparingDetail(provider: ${provider == null ? 'none' : 'kept'}, '
      'progress: ${progress ?? 'none'}, stage: ${stage?.wireName ?? 'none'})';
}
