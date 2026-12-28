import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/detail/plugin_settings_text.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/features/plugins/providers/plugin_settings_port.dart';
import 'package:golpo_core/golpo_core.dart';

// Reading, resolving, validating and writing the settings the manifest
// declares. The schema carries only key, label, type, default and (enum)
// options, so the only constraints are the manifest's own limits: a string
// is at most [ManifestLimits.stringDefaultMaxLength] characters (counted as
// code points, the way the manifest validator counts them) and an integer is
// a whole number within +-[ManifestLimits.maxSafeInteger].

const stringTooLongMessage =
    'Use at most ${ManifestLimits.stringDefaultMaxLength} characters.';
const integerInvalidMessage = 'Enter a whole number.';
const integerOutOfRangeMessage =
    'Enter a number between -${ManifestLimits.maxSafeInteger} and '
    '${ManifestLimits.maxSafeInteger}.';
const optionInvalidMessage = 'Choose one of the listed options.';
const valueInvalidMessage = 'This value is not allowed.';

/// The result of reading what the user typed.
sealed class SettingInput {
  const SettingInput();
}

final class SettingInputValid extends SettingInput {
  const SettingInputValid(this.value);
  final Object value;
}

final class SettingInputInvalid extends SettingInput {
  const SettingInputInvalid(this.message);
  final String message;
}

/// Reads [raw] (what a text field holds) as a value of [field].
///
/// Strings are kept exactly as typed (no trimming; a blank value is allowed
/// and stored). Integers are trimmed, must be digits with an optional leading
/// minus, and empty input is an error, not a reset: "Reset to default" is its
/// own action.
SettingInput parseSettingInput(SettingField field, String raw) {
  switch (field.type) {
    case SettingType.string:
      if (raw.runes.length > ManifestLimits.stringDefaultMaxLength) {
        return const SettingInputInvalid(stringTooLongMessage);
      }
      return SettingInputValid(raw);
    case SettingType.integer:
      final text = raw.trim();
      if (!RegExp(r'^-?[0-9]+$').hasMatch(text)) {
        return const SettingInputInvalid(integerInvalidMessage);
      }
      final big = BigInt.parse(text);
      if (big.abs() > BigInt.from(ManifestLimits.maxSafeInteger)) {
        return const SettingInputInvalid(integerOutOfRangeMessage);
      }
      return SettingInputValid(big.toInt());
    case SettingType.boolean:
      return raw == 'true' || raw == 'false'
          ? SettingInputValid(raw == 'true')
          : const SettingInputInvalid(valueInvalidMessage);
    case SettingType.enumeration:
      return field.options.any((o) => o.value == raw)
          ? SettingInputValid(raw)
          : const SettingInputInvalid(optionInvalidMessage);
    // A secret is not edited here and never stored with ordinary settings.
    case SettingType.secret:
      return const SettingInputInvalid(valueInvalidMessage);
  }
}

/// Checks an already typed [value] against [field].
SettingInput validateSettingValue(SettingField field, Object? value) {
  switch (field.type) {
    case SettingType.string:
      return value is String
          ? parseSettingInput(field, value)
          : const SettingInputInvalid(valueInvalidMessage);
    case SettingType.integer:
      return value is int
          ? parseSettingInput(field, '$value')
          : const SettingInputInvalid(valueInvalidMessage);
    case SettingType.boolean:
      return value is bool
          ? SettingInputValid(value)
          : const SettingInputInvalid(valueInvalidMessage);
    case SettingType.enumeration:
      return value is String
          ? parseSettingInput(field, value)
          : const SettingInputInvalid(valueInvalidMessage);
    case SettingType.secret:
      return const SettingInputInvalid(valueInvalidMessage);
  }
}

/// Whether a stored [value] has the declared type (the host's own rule for
/// `host.settings.get`).
bool settingValueFits(SettingField field, Object? value) =>
    switch (field.type) {
      SettingType.string => value is String,
      SettingType.boolean => value is bool,
      SettingType.integer => value is int,
      SettingType.enumeration =>
        value is String && field.options.any((o) => o.value == value),
      SettingType.secret => false,
    };

/// One setting as a row shows it.
final class SettingState {
  const SettingState({
    required this.field,
    required this.value,
    required this.modified,
  });

  final SettingField field;

  /// The effective value: the stored one when it fits the declaration, else
  /// the declared default (so a value left over from an older schema, or one
  /// of the wrong type, shows as the default and `host.settings.get` agrees).
  final Object? value;

  /// Whether a valid stored value differs from the default, so "Reset to
  /// default" has something to do.
  final bool modified;
}

/// [field] resolved against the [stored] values.
SettingState resolveSetting(SettingField field, Map<String, Object?> stored) {
  final fits =
      stored.containsKey(field.key) &&
      settingValueFits(field, stored[field.key]);
  final value = fits ? stored[field.key] : field.defaultValue;
  return SettingState(
    field: field,
    value: value,
    modified: fits && value != field.defaultValue,
  );
}

/// The stored values of one plugin, re-read when the port reports a change.
final pluginStoredSettingsProvider = StreamProvider.autoDispose
    .family<Map<String, Object?>, String>((ref, pluginId) {
      final port = ref.watch(pluginSettingsPortProvider);
      return reloadingStream(port.settingsChanges(pluginId), () async {
        return Map<String, Object?>.unmodifiable(
          await port.readSettings(pluginId),
        );
      });
    });

/// What happened to an edit.
sealed class SettingSaveOutcome {
  const SettingSaveOutcome();
}

final class SettingSaved extends SettingSaveOutcome {
  const SettingSaved();
}

/// The value was refused (by the screen's own check or by the store); the
/// previous value stays. [message] is shown next to the setting.
final class SettingRejected extends SettingSaveOutcome {
  const SettingRejected(this.message);
  final String message;
}

/// The write failed or the plugin is gone; the previous value stays.
final class SettingSaveFailed extends SettingSaveOutcome {
  const SettingSaveFailed();
}

/// Writes of one plugin's settings.
class PluginSettingsActions {
  PluginSettingsActions(this._ref);

  final Ref _ref;

  PluginSettingsPort get _port => _ref.read(pluginSettingsPortProvider);

  /// Stores [value] as the value of [field] after checking it.
  Future<SettingSaveOutcome> save(
    String pluginId,
    SettingField field,
    Object value,
  ) async {
    final checked = validateSettingValue(field, value);
    if (checked case SettingInputInvalid(:final message)) {
      return SettingRejected(message);
    }
    try {
      return switch (await _port.writeSetting(pluginId, field.key, value)) {
        SettingWriteStatus.saved => const SettingSaved(),
        SettingWriteStatus.rejected => const SettingRejected(
          valueInvalidMessage,
        ),
        SettingWriteStatus.notInstalled => const SettingSaveFailed(),
      };
    } on Object {
      return const SettingSaveFailed();
    }
  }

  /// Removes the stored value of [key], so the default applies again.
  Future<SettingSaveOutcome> reset(String pluginId, String key) async {
    try {
      return switch (await _port.resetSetting(pluginId, key)) {
        SettingWriteStatus.saved => const SettingSaved(),
        SettingWriteStatus.rejected ||
        SettingWriteStatus.notInstalled => const SettingSaveFailed(),
      };
    } on Object {
      return const SettingSaveFailed();
    }
  }
}

final pluginSettingsActionsProvider = Provider<PluginSettingsActions>(
  PluginSettingsActions.new,
);

/// Whether the secret setting [key] of [pluginId] has a value. Only this
/// yes or no is ever held; the value never reaches the app's state.
final pluginSecretSetProvider = FutureProvider.autoDispose
    .family<bool, ({String pluginId, String key})>(
      (ref, id) => ref
          .watch(pluginSettingsPortProvider)
          .isSecretSet(id.pluginId, id.key),
    );

/// How often a secret setting of each plugin was changed or removed since the
/// app started, by plugin id. Never a value, nor which setting.
class PluginSecretChangesNotifier extends Notifier<Map<String, int>> {
  @override
  Map<String, int> build() => const {};

  void changed(String pluginId) =>
      state = {...state, pluginId: (state[pluginId] ?? 0) + 1};
}

/// Tells who depends on a plugin's secret settings that one changed.
final pluginSecretChangesProvider =
    NotifierProvider<PluginSecretChangesNotifier, Map<String, int>>(
      PluginSecretChangesNotifier.new,
    );

/// What happened to a secret edit.
sealed class SecretSaveOutcome {
  const SecretSaveOutcome();
}

final class SecretSaved extends SecretSaveOutcome {
  const SecretSaved();
}

/// Refused or failed; [message] is host text without any value.
final class SecretNotSaved extends SecretSaveOutcome {
  const SecretNotSaved(this.message);
  final String message;
}

/// The host text of a secret store [status] other than saved.
String secretStatusMessage(SecretWriteStatus status, {required String label}) =>
    switch (status) {
      SecretWriteStatus.saved => '',
      SecretWriteStatus.blank => secretBlankText,
      SecretWriteStatus.tooLong => secretTooLongText,
      SecretWriteStatus.invalidText => secretInvalidText,
      SecretWriteStatus.keychainUnavailable => secretKeychainText,
      SecretWriteStatus.notDeclared ||
      SecretWriteStatus.notInstalled => secretSaveFailedText(label),
    };

/// Writes of one plugin's secret settings. A value passes through [save] to
/// the port and is kept nowhere.
class PluginSecretActions {
  PluginSecretActions(this._ref);

  final Ref _ref;

  PluginSettingsPort get _port => _ref.read(pluginSettingsPortProvider);

  void _changed(String pluginId, String key) {
    _ref.invalidate(pluginSecretSetProvider((pluginId: pluginId, key: key)));
    _ref.read(pluginSecretChangesProvider.notifier).changed(pluginId);
  }

  /// Stores [value] as the secret [field]. A blank value is refused here,
  /// before anything is sent.
  Future<SecretSaveOutcome> save(
    String pluginId,
    SettingField field,
    String value,
  ) async {
    if (value.trim().isEmpty) return const SecretNotSaved(secretBlankText);
    try {
      final status = await _port.writeSecret(pluginId, field.key, value);
      if (status == SecretWriteStatus.saved) {
        _changed(pluginId, field.key);
        return const SecretSaved();
      }
      return SecretNotSaved(secretStatusMessage(status, label: field.label));
    } on Object {
      return const SecretNotSaved(secretKeychainText);
    }
  }

  Future<SecretSaveOutcome> remove(String pluginId, SettingField field) async {
    try {
      final status = await _port.removeSecret(pluginId, field.key);
      if (status == SecretWriteStatus.saved) {
        _changed(pluginId, field.key);
        return const SecretSaved();
      }
      return SecretNotSaved(secretRemoveFailedText(field.label));
    } on Object {
      return SecretNotSaved(secretRemoveFailedText(field.label));
    }
  }
}

final pluginSecretActionsProvider = Provider<PluginSecretActions>(
  PluginSecretActions.new,
);
