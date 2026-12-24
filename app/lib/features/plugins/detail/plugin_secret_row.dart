import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/detail/plugin_settings_text.dart';
import 'package:golpo/features/plugins/providers/plugin_settings.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// The row and sheet of a `secret` setting (an API key).
//
// Where a typed key lives: only in the text controller of [_SecretSheet] and,
// for the one call of Save, in the argument of
// `PluginSecretActions.save`. The controller is cleared on Save, on Cancel
// and when the sheet is disposed. The key is never put in provider state, a
// route, a log, an exception, a semantics label or a message, and the field
// is never pre-filled, even when a key is set.

const secretRowKey = _KeyOf('plugin-secret-row-');
const secretSheetKey = ValueKey('plugin-secret-sheet');
const secretFieldKey = ValueKey('plugin-secret-field');
const secretSaveKey = ValueKey('plugin-secret-save');
const secretCancelKey = ValueKey('plugin-secret-cancel');
const secretRemoveKey = ValueKey('plugin-secret-remove');
const secretErrorKey = ValueKey('plugin-secret-error');
const secretRemoveConfirmKey = ValueKey('plugin-secret-remove-confirm');
const secretRemoveCancelKey = ValueKey('plugin-secret-remove-cancel');

class _KeyOf {
  const _KeyOf(this.prefix);
  final String prefix;
  ValueKey<String> call(String key) => ValueKey('$prefix$key');
}

const double _minTarget = 48;

/// One secret setting: its label and "Set" or "Not set", never the value.
class SecretSettingRow extends ConsumerWidget {
  const SecretSettingRow({
    super.key,
    required this.pluginId,
    required this.field,
    required this.editable,
  });

  final String pluginId;
  final SettingField field;
  final bool editable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final state = ref.watch(
      pluginSecretSetProvider((pluginId: pluginId, key: field.key)),
    );
    final stateText = state.when(
      data: (set) => set ? secretSetLabel : secretNotSetLabel,
      loading: () => secretCheckingLabel,
      error: (_, _) => secretUnavailableLabel,
    );
    final isSet = state.value ?? false;
    final usable = editable && state.hasValue;
    Future<void> open() async {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        // The root navigator: a sheet on the shell's nested navigator is
        // already shrunk by the shell Scaffold's keyboard resize, and its own
        // keyboard padding then left a viewport of zero height (a blank sheet).
        useRootNavigator: true,
        builder: (_) =>
            _SecretSheet(pluginId: pluginId, field: field, isSet: isSet),
      );
    }

    return Semantics(
      container: true,
      button: true,
      enabled: usable,
      label: secretRowSpoken(field.label, stateText),
      excludeSemantics: true,
      onTap: usable ? () => unawaited(open()) : null,
      child: InkWell(
        key: secretRowKey(field.key),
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
                    children: [
                      Text(field.label, style: theme.textTheme.bodyLarge),
                      Text(
                        stateText,
                        key: ValueKey('plugin-secret-state-${field.key}'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: GolpoSpacing.md),
                Icon(Icons.key_outlined, color: palette.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SecretSheet extends ConsumerStatefulWidget {
  const _SecretSheet({
    required this.pluginId,
    required this.field,
    required this.isSet,
  });

  final String pluginId;
  final SettingField field;
  final bool isSet;

  @override
  ConsumerState<_SecretSheet> createState() => _SecretSheetState();
}

class _SecretSheetState extends ConsumerState<_SecretSheet> {
  // Never given initial text: the saved key is not shown again.
  final TextEditingController _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.clear();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final outcome = await ref
        .read(pluginSecretActionsProvider)
        .save(widget.pluginId, widget.field, _controller.text);
    if (!mounted) return;
    switch (outcome) {
      case SecretSaved():
        _controller.clear();
        Navigator.of(context).pop();
      case SecretNotSaved(:final message):
        setState(() {
          _busy = false;
          _error = message;
        });
    }
  }

  void _cancel() {
    _controller.clear();
    Navigator.of(context).pop();
  }

  Future<void> _remove() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _RemoveDialog(label: widget.field.label),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final outcome = await ref
        .read(pluginSecretActionsProvider)
        .remove(widget.pluginId, widget.field);
    if (!mounted) return;
    switch (outcome) {
      case SecretSaved():
        _controller.clear();
        Navigator.of(context).pop();
      case SecretNotSaved(:final message):
        setState(() {
          _busy = false;
          _error = message;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final isSet = widget.isSet;
    return PopScope(
      canPop: !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _controller.clear();
      },
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Padding(
            key: secretSheetKey,
            padding: const EdgeInsets.fromLTRB(
              GolpoSpacing.xl,
              GolpoSpacing.md,
              GolpoSpacing.xl,
              GolpoSpacing.xl,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    widget.field.label,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                const SizedBox(height: GolpoSpacing.sm),
                Text(
                  secretSheetHint(isSet),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.muted,
                  ),
                ),
                const SizedBox(height: GolpoSpacing.md),
                TextField(
                  key: secretFieldKey,
                  controller: _controller,
                  autofocus: true,
                  enabled: !_busy,
                  obscureText: true,
                  // No spelling help, no keyboard learning, and no autofill
                  // hints, so a password manager is not asked to save it.
                  // Pasting still works.
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  autofillHints: null,
                  keyboardType: TextInputType.visiblePassword,
                  textInputAction: TextInputAction.done,
                  maxLines: 1,
                  decoration: const InputDecoration(
                    labelText: secretFieldLabel,
                  ),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                  onSubmitted: (_) => unawaited(_save()),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: GolpoSpacing.sm),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _error!,
                        key: secretErrorKey,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.danger,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: GolpoSpacing.md),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: GolpoSpacing.sm,
                  runSpacing: GolpoSpacing.sm,
                  children: [
                    if (isSet)
                      TextButton(
                        key: secretRemoveKey,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(_minTarget, _minTarget),
                          foregroundColor: palette.danger,
                        ),
                        onPressed: _busy ? null : () => unawaited(_remove()),
                        child: const Text(secretRemoveLabel),
                      ),
                    TextButton(
                      key: secretCancelKey,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(_minTarget, _minTarget),
                      ),
                      onPressed: _busy ? null : _cancel,
                      child: const Text(settingCancelLabel),
                    ),
                    FilledButton(
                      key: secretSaveKey,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(_minTarget, _minTarget),
                      ),
                      onPressed: _busy ? null : () => unawaited(_save()),
                      child: Text(
                        isSet ? secretReplaceLabel : settingSaveLabel,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RemoveDialog extends StatelessWidget {
  const _RemoveDialog({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(secretRemoveTitle(label)),
      content: const Text(secretRemoveBody),
      scrollable: true,
      actions: [
        TextButton(
          key: secretRemoveCancelKey,
          style: TextButton.styleFrom(
            minimumSize: const Size(_minTarget, _minTarget),
          ),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text(settingCancelLabel),
        ),
        FilledButton(
          key: secretRemoveConfirmKey,
          style: FilledButton.styleFrom(
            minimumSize: const Size(_minTarget, _minTarget),
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text(secretRemoveLabel),
        ),
      ],
    );
  }
}
