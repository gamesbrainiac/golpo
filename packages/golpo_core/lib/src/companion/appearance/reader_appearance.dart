/// The reader's appearance settings: font size, family, line spacing and
/// margins (add-companion-texts task 2.12, spec "Appearance settings").
///
/// Global, not per book ("kept across books"): four key/value rows in the
/// settings store. They are NOT excluded from the library backup
/// (`isBackupSettingExcluded` keeps them): reading comfort travels with the
/// user, not the device. Layout-time only: the text cache never changes.
library;

import 'dart:async';

import '../../../library/settings_store.dart';

/// Settings key of the font size step (an index into
/// [ReaderAppearance.fontPercents]).
const String readerFontStepSettingKey = 'reader.fontStep';

/// Settings key of the typeface (`serif` or `sans`).
const String readerTypefaceSettingKey = 'reader.typeface';

/// Settings key of the line spacing (`compact`, `normal` or `relaxed`).
const String readerLineSpacingSettingKey = 'reader.lineSpacing';

/// Settings key of the margin width (`narrow`, `medium` or `wide`).
const String readerMarginSettingKey = 'reader.margins';

/// The reader's text family.
enum ReaderTypeface {
  serif('Serif'),
  sans('Sans');

  const ReaderTypeface(this.label);

  /// What the control shows and announces.
  final String label;
}

/// Spacing between lines, as a multiple of the font size.
enum ReaderLineSpacing {
  compact('Compact', 1.35),
  normal('Normal', 1.55),
  relaxed('Relaxed', 1.8);

  const ReaderLineSpacing(this.label, this.height);

  final String label;

  /// The line height multiplier.
  final double height;
}

/// Width of the empty space left and right of the text.
enum ReaderMargin {
  narrow('Narrow', 12),
  medium('Medium', 24),
  wide('Wide', 40);

  const ReaderMargin(this.label, this.logicalPixels);

  final String label;

  /// Each side, in logical pixels (not scaled by the system text scale).
  final double logicalPixels;
}

/// One immutable choice of every appearance setting.
final class ReaderAppearance {
  /// Creates an appearance; [fontStep] is clamped to the valid steps.
  const ReaderAppearance({
    int fontStep = defaultFontStep,
    this.typeface = ReaderTypeface.serif,
    this.lineSpacing = ReaderLineSpacing.normal,
    this.margin = ReaderMargin.medium,
  }) : fontStep = fontStep < minFontStep
           ? minFontStep
           : fontStep > maxFontStep
           ? maxFontStep
           : fontStep;

  /// The font sizes, as percent of the base size: ten steps from 80 to 250.
  static const List<int> fontPercents = [
    80,
    90,
    100,
    110,
    125,
    140,
    160,
    185,
    215,
    250,
  ];

  /// The step of 100 percent.
  static const int defaultFontStep = 2;

  /// The first step.
  static const int minFontStep = 0;

  /// The last step.
  static const int maxFontStep = 9;

  /// The base body size in logical pixels at 100 percent.
  static const double baseFontSize = 18;

  /// Index into [fontPercents].
  final int fontStep;
  final ReaderTypeface typeface;
  final ReaderLineSpacing lineSpacing;
  final ReaderMargin margin;

  /// The font size percentage of [fontStep].
  int get fontPercent => fontPercents[fontStep];

  /// Whether another larger step exists.
  bool get canIncrease => fontStep < maxFontStep;

  /// Whether another smaller step exists.
  bool get canDecrease => fontStep > minFontStep;

  ReaderAppearance copyWith({
    int? fontStep,
    ReaderTypeface? typeface,
    ReaderLineSpacing? lineSpacing,
    ReaderMargin? margin,
  }) => ReaderAppearance(
    fontStep: fontStep ?? this.fontStep,
    typeface: typeface ?? this.typeface,
    lineSpacing: lineSpacing ?? this.lineSpacing,
    margin: margin ?? this.margin,
  );

  @override
  bool operator ==(Object other) =>
      other is ReaderAppearance &&
      other.fontStep == fontStep &&
      other.typeface == typeface &&
      other.lineSpacing == lineSpacing &&
      other.margin == margin;

  @override
  int get hashCode => Object.hash(fontStep, typeface, lineSpacing, margin);

  @override
  String toString() =>
      'ReaderAppearance($fontPercent%, ${typeface.name}, '
      '${lineSpacing.name}, ${margin.name})';
}

/// Reads and writes the global [ReaderAppearance] in a [SettingsStore].
///
/// A missing, unknown or out-of-range stored value falls back to its default
/// for that field only; the other fields keep their stored values.
final class ReaderAppearanceSettings {
  /// Creates the settings on [store].
  const ReaderAppearanceSettings(this._store);

  final SettingsStore _store;

  static const List<String> _keys = [
    readerFontStepSettingKey,
    readerTypefaceSettingKey,
    readerLineSpacingSettingKey,
    readerMarginSettingKey,
  ];

  /// The stored appearance (defaults for anything unset or unreadable).
  Future<ReaderAppearance> load() async {
    const defaults = ReaderAppearance();
    final step = await _store.getInt(readerFontStepSettingKey);
    final typeface = await _store.getString(readerTypefaceSettingKey);
    final spacing = await _store.getString(readerLineSpacingSettingKey);
    final margin = await _store.getString(readerMarginSettingKey);
    return ReaderAppearance(
      fontStep:
          step != null &&
              step >= ReaderAppearance.minFontStep &&
              step <= ReaderAppearance.maxFontStep
          ? step
          : defaults.fontStep,
      typeface: _byName(ReaderTypeface.values, typeface, defaults.typeface),
      lineSpacing: _byName(
        ReaderLineSpacing.values,
        spacing,
        defaults.lineSpacing,
      ),
      margin: _byName(ReaderMargin.values, margin, defaults.margin),
    );
  }

  /// Stores every field of [appearance].
  Future<void> save(ReaderAppearance appearance) async {
    await _store.setInt(readerFontStepSettingKey, appearance.fontStep);
    await _store.setString(readerTypefaceSettingKey, appearance.typeface.name);
    await _store.setString(
      readerLineSpacingSettingKey,
      appearance.lineSpacing.name,
    );
    await _store.setString(readerMarginSettingKey, appearance.margin.name);
  }

  /// Back to the defaults: removes the four rows.
  Future<void> reset() async {
    for (final key in _keys) {
      await _store.remove(key);
    }
  }

  /// The appearance now and after every change, without repeats. Several
  /// readers (the reader of any book) see the same value.
  Stream<ReaderAppearance> watch() {
    late StreamController<ReaderAppearance> controller;
    final subscriptions = <StreamSubscription<String?>>[];
    ReaderAppearance? last;
    var pending = false;
    var running = false;

    Future<void> refresh() async {
      if (running) {
        pending = true;
        return;
      }
      running = true;
      try {
        do {
          pending = false;
          final value = await load();
          if (controller.isClosed) return;
          if (value != last) {
            last = value;
            controller.add(value);
          }
        } while (pending);
      } on Object catch (error, stack) {
        if (!controller.isClosed) controller.addError(error, stack);
      } finally {
        running = false;
      }
    }

    controller = StreamController<ReaderAppearance>(
      onListen: () {
        for (final key in _keys) {
          subscriptions.add(
            _store.watchString(key).listen((_) => unawaited(refresh())),
          );
        }
      },
      onCancel: () async {
        for (final s in subscriptions) {
          await s.cancel();
        }
        subscriptions.clear();
        await controller.close();
      },
    );
    return controller.stream;
  }

  static T _byName<T extends Enum>(List<T> values, String? name, T fallback) {
    for (final v in values) {
      if (v.name == name) return v;
    }
    return fallback;
  }
}
