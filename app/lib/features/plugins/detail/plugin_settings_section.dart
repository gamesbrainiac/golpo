import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/detail/plugin_secret_row.dart';
import 'package:golpo/features/plugins/detail/plugin_settings_text.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_settings.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the settings section's parts, for tests.
const settingsSectionKey = ValueKey('plugin-settings');
const settingsLoadingKey = ValueKey('plugin-settings-loading');
const settingsErrorKey = ValueKey('plugin-settings-error');
const settingsRetryKey = ValueKey('plugin-settings-retry');
const settingsNoteKey = ValueKey('plugin-settings-note');
const settingsEditorFieldKey = ValueKey('plugin-setting-editor-field');
const settingsEditorSaveKey = ValueKey('plugin-setting-editor-save');
const settingsEditorCancelKey = ValueKey('plugin-setting-editor-cancel');
const settingsEditorErrorKey = ValueKey('plugin-setting-editor-error');
const settingsPickerKey = ValueKey('plugin-setting-picker');

/// Key of the row of setting [key].
ValueKey<String> settingRowKey(String key) => ValueKey('plugin-setting-$key');

/// Key of the control of setting [key]: the switch, or the tappable row.
ValueKey<String> settingControlKey(String key) =>
    ValueKey('plugin-setting-control-$key');

/// Key of the text that shows the current value of setting [key].
ValueKey<String> settingValueKey(String key) =>
    ValueKey('plugin-setting-value-$key');

/// Key of the label text of setting [key].
ValueKey<String> settingLabelKey(String key) =>
    ValueKey('plugin-setting-label-$key');

/// Key of the message under setting [key].
ValueKey<String> settingErrorKey(String key) =>
    ValueKey('plugin-setting-error-$key');

/// Key of "Reset to default" of setting [key].
ValueKey<String> settingResetKey(String key) =>
    ValueKey('plugin-setting-reset-$key');

/// Key of the saving indicator of setting [key].
ValueKey<String> settingBusyKey(String key) =>
    ValueKey('plugin-setting-busy-$key');

/// Key of option [value] in the picker.
ValueKey<String> settingOptionKey(String value) =>
    ValueKey('plugin-setting-option-$value');

const double _minTarget = 48;

/// Whether the settings of a plugin in [state] can be edited. A locked or
/// damaged plugin cannot (its data is not trusted to be intact or it may not
/// be used); a disabled, paused, outdated or unverified one can, because
/// the values are only read when the plugin runs.
bool settingsEditable(PluginUiState state) =>
    state is! PluginUiLocked && state is! PluginUiDamaged;

/// One row per declared setting, in manifest order. Switches and pickers
/// save at once; text and number rows open an editor and save on "Save".
/// A failed save leaves the previous value and says so under the row.
class PluginSettingsSection extends ConsumerWidget {
  const PluginSettingsSection({super.key, required this.plugin});

  final InstalledPluginView plugin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final p = plugin;
    final stored = ref.watch(pluginStoredSettingsProvider(p.pluginId));
    final editable = settingsEditable(p.state);

    Widget body() {
      final values = stored.value;
      if (values == null) {
        if (stored.hasError) {
          return _LoadError(
            onRetry: () =>
                ref.invalidate(pluginStoredSettingsProvider(p.pluginId)),
          );
        }
        return const Padding(
          padding: EdgeInsets.all(GolpoSpacing.xl),
          child: Center(
            child: CircularProgressIndicator(key: settingsLoadingKey),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!editable)
            Padding(
              padding: const EdgeInsets.only(bottom: GolpoSpacing.md),
              child: Text(
                p.state is PluginUiLocked
                    ? settingsLockedNote
                    : settingsDamagedNote,
                key: settingsNoteKey,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.muted,
                ),
              ),
            ),
          for (final field in p.settings)
            _SettingRow(
              key: settingRowKey(field.key),
              pluginId: p.pluginId,
              state: resolveSetting(field, values),
              editable: editable,
            ),
          // Keys: only "Set" or "Not set" is ever shown.
          for (final field in p.secretSettings)
            SecretSettingRow(
              key: settingRowKey(field.key),
              pluginId: p.pluginId,
              field: field,
              editable: editable,
            ),
        ],
      );
    }

    return DecoratedBox(
      key: settingsSectionKey,
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(GolpoSpacing.xxl),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: GolpoSpacing.xl,
          vertical: GolpoSpacing.md,
        ),
        child: body(),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Padding(
      key: settingsErrorKey,
      padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              settingsLoadErrorTitle,
              style: theme.textTheme.bodyLarge,
            ),
          ),
          Text(
            settingsLoadErrorBody,
            style: theme.textTheme.bodySmall?.copyWith(color: palette.muted),
          ),
          const SizedBox(height: GolpoSpacing.md),
          OutlinedButton(
            key: settingsRetryKey,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(_minTarget, _minTarget),
            ),
            onPressed: onRetry,
            child: const Text(settingsRetryLabel),
          ),
        ],
      ),
    );
  }
}

class _SettingRow extends ConsumerStatefulWidget {
  const _SettingRow({
    super.key,
    required this.pluginId,
    required this.state,
    required this.editable,
  });

  final String pluginId;
  final SettingState state;
  final bool editable;

  @override
  ConsumerState<_SettingRow> createState() => _SettingRowState();
}

class _SettingRowState extends ConsumerState<_SettingRow> {
  bool _saving = false;
  Object? _pending;
  String? _error;

  SettingField get _field => widget.state.field;

  Future<void> _run(
    Future<SettingSaveOutcome> Function() action, {
    Object? pending,
    required String failedText,
  }) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _pending = pending;
      _error = null;
    });
    final outcome = await action();
    if (!mounted) return;
    setState(() {
      _saving = false;
      _pending = null;
      _error = switch (outcome) {
        SettingSaved() => null,
        SettingRejected(:final message) => message,
        SettingSaveFailed() => failedText,
      };
    });
  }

  Future<void> _save(Object value) => _run(
    () => ref
        .read(pluginSettingsActionsProvider)
        .save(widget.pluginId, _field, value),
    pending: value,
    failedText: settingSaveFailedText(_field.label),
  );

  Future<void> _reset() => _run(
    () => ref
        .read(pluginSettingsActionsProvider)
        .reset(widget.pluginId, _field.key),
    failedText: settingResetFailedText(_field.label),
  );

  Future<void> _edit() async {
    final value = await showDialog<Object>(
      context: context,
      builder: (_) => _EditDialog(field: _field, initial: widget.state.value),
    );
    if (value == null || !mounted) return;
    if (value == widget.state.value) return;
    await _save(value);
  }

  Future<void> _pick() async {
    final value = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          _OptionSheet(field: _field, current: widget.state.value as String?),
    );
    if (value == null || !mounted) return;
    if (value == widget.state.value) return;
    await _save(value);
  }

  String _display(Object? value) {
    switch (_field.type) {
      case SettingType.enumeration:
        final match = _field.options.where((o) => o.value == value);
        return match.isEmpty ? '$value' : match.first.label;
      case SettingType.boolean:
        return value == true ? 'On' : 'Off';
      case SettingType.string:
        return value is String && value.isNotEmpty ? value : settingEmptyValue;
      case SettingType.integer:
        return '$value';
      case SettingType.secret:
        // Never show a secret; its row is `SecretSettingRow`.
        return settingEmptyValue;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final s = widget.state;
    final field = _field;
    final shown = _saving && _pending != null ? _pending : s.value;
    final isDefault = shown == field.defaultValue;
    final usable = widget.editable && !_saving;
    final valueText = _display(shown);
    final spoken = settingValueSpoken(valueText, isDefault: isDefault);

    final label = Text(
      field.label,
      key: settingLabelKey(field.key),
      style: theme.textTheme.bodyLarge,
    );
    final value = Text(
      valueText,
      key: settingValueKey(field.key),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall?.copyWith(color: palette.muted),
    );
    final busy = _saving
        ? const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          )
        : null;

    Widget control;
    if (field.type == SettingType.boolean) {
      control = Semantics(
        container: true,
        label: field.label,
        toggled: shown == true,
        enabled: usable,
        excludeSemantics: true,
        onTap: usable ? () => unawaited(_save(shown != true)) : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _minTarget),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: GolpoSpacing.md,
                  ),
                  child: label,
                ),
              ),
              const SizedBox(width: GolpoSpacing.md),
              if (busy != null)
                SizedBox(
                  key: settingBusyKey(field.key),
                  width: _minTarget,
                  height: _minTarget,
                  child: Center(child: busy),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: _minTarget,
                    minHeight: _minTarget,
                  ),
                  child: Switch(
                    key: settingControlKey(field.key),
                    value: shown == true,
                    onChanged: usable ? (on) => unawaited(_save(on)) : null,
                  ),
                ),
            ],
          ),
        ),
      );
    } else {
      final open = field.type == SettingType.enumeration ? _pick : _edit;
      control = Semantics(
        container: true,
        button: true,
        enabled: usable,
        label: '${field.label}, $spoken',
        hint: field.type == SettingType.enumeration
            ? settingOptionsHint
            : settingTapHint,
        excludeSemantics: true,
        onTap: usable ? () => unawaited(open()) : null,
        child: InkWell(
          key: settingControlKey(field.key),
          onTap: usable ? () => unawaited(open()) : null,
          borderRadius: BorderRadius.circular(GolpoSpacing.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _minTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.md),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [label, value],
                    ),
                  ),
                  const SizedBox(width: GolpoSpacing.md),
                  if (busy != null)
                    SizedBox(
                      key: settingBusyKey(field.key),
                      width: 24,
                      height: 24,
                      child: busy,
                    )
                  else
                    Icon(
                      field.type == SettingType.enumeration
                          ? Icons.unfold_more
                          : Icons.edit_outlined,
                      color: palette.muted,
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        control,
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: GolpoSpacing.sm),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                key: settingErrorKey(field.key),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.danger,
                ),
              ),
            ),
          ),
        if (s.modified && widget.editable)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Semantics(
              button: true,
              container: true,
              label: settingResetSpoken(field.label),
              excludeSemantics: true,
              enabled: !_saving,
              onTap: _saving ? null : () => unawaited(_reset()),
              child: TextButton(
                key: settingResetKey(field.key),
                style: TextButton.styleFrom(
                  minimumSize: const Size(_minTarget, _minTarget),
                ),
                onPressed: _saving ? null : () => unawaited(_reset()),
                child: const Text(settingResetLabel),
              ),
            ),
          ),
      ],
    );
  }
}

/// The editor of a string or integer setting.
class _EditDialog extends StatefulWidget {
  const _EditDialog({required this.field, required this.initial});

  final SettingField field;
  final Object? initial;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial == null ? '' : '${widget.initial}',
  );
  String? _error;

  bool get _isInteger => widget.field.type == SettingType.integer;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Live check while typing: only over-long text or odd characters are
  /// reported before "Save" (an empty or half-typed number is not an error
  /// yet).
  void _changed(String text) {
    final result = parseSettingInput(widget.field, text);
    setState(() {
      _error = switch (result) {
        SettingInputInvalid(:final message) when text.isNotEmpty => message,
        _ => null,
      };
    });
  }

  void _submit() {
    switch (parseSettingInput(widget.field, _controller.text)) {
      case SettingInputValid(:final value):
        Navigator.of(context).pop(value);
      case SettingInputInvalid(:final message):
        setState(() => _error = message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    return AlertDialog(
      title: Text(settingEditTitle(widget.field.label)),
      scrollable: true,
      content: TextField(
        key: settingsEditorFieldKey,
        controller: _controller,
        autofocus: true,
        keyboardType: _isInteger
            ? const TextInputType.numberWithOptions(signed: true)
            : TextInputType.text,
        textInputAction: TextInputAction.done,
        inputFormatters: [
          if (_isInteger) FilteringTextInputFormatter.allow(RegExp('[0-9-]')),
        ],
        maxLines: 1,
        decoration: InputDecoration(
          labelText: widget.field.label,
          error: _error == null
              ? null
              : Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    key: settingsEditorErrorKey,
                    style: TextStyle(color: palette.danger),
                  ),
                ),
        ),
        onChanged: _changed,
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          key: settingsEditorCancelKey,
          style: TextButton.styleFrom(
            minimumSize: const Size(_minTarget, _minTarget),
          ),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(settingCancelLabel),
        ),
        FilledButton(
          key: settingsEditorSaveKey,
          style: FilledButton.styleFrom(
            minimumSize: const Size(_minTarget, _minTarget),
          ),
          onPressed: _submit,
          child: const Text(settingSaveLabel),
        ),
      ],
    );
  }
}

/// The picker of an enum setting: the declared option labels, one chosen.
class _OptionSheet extends StatelessWidget {
  const _OptionSheet({required this.field, required this.current});

  final SettingField field;
  final String? current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return SafeArea(
      child: Column(
        key: settingsPickerKey,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: GolpoSpacing.xl,
              vertical: GolpoSpacing.md,
            ),
            child: Semantics(
              header: true,
              child: Text(field.label, style: theme.textTheme.titleMedium),
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final option in field.options)
                  Semantics(
                    container: true,
                    inMutuallyExclusiveGroup: true,
                    checked: option.value == current,
                    label: option.label,
                    excludeSemantics: true,
                    onTap: () => Navigator.of(context).pop(option.value),
                    child: InkWell(
                      key: settingOptionKey(option.value),
                      onTap: () => Navigator.of(context).pop(option.value),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: _minTarget,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: GolpoSpacing.xl,
                            vertical: GolpoSpacing.md,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                option.value == current
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_unchecked,
                                color: option.value == current
                                    ? palette.accent
                                    : palette.muted,
                              ),
                              const SizedBox(width: GolpoSpacing.lg),
                              Expanded(
                                child: Text(
                                  option.label,
                                  style: theme.textTheme.bodyLarge,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
