/// The "Updates" card of the plugin detail screen (task 6.14 of
/// add-plugin-runtime; plugin-management spec, "Updates for plugins installed
/// from a link").
///
/// For a plugin installed from a link: "Update available" with an Update
/// button, "Check for updates", and the per-plugin switch. For a plugin
/// installed from a file: the note that updates are installed by hand and
/// nothing else. For a built-in plugin whose newer version asks for new access:
/// "Update available" with the Update button and nothing else. Update goes through the consent hook (the permission change
/// screen, or the full consent screen with the same-author warning and the
/// risk tick for an unsigned plugin); nothing is installed before the user
/// approves there.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/add/install_sources.dart';
import 'package:golpo/features/plugins/update/link_update_port.dart';
import 'package:golpo/features/plugins/update/link_update_providers.dart';
import 'package:golpo/features/plugins/update/link_update_text.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show updatesByHandNotice;
import 'package:material_ui/material_ui.dart';

const _minTarget = 48.0;

const updateSectionKey = ValueKey('plugin-update-section');
const updateAvailableDetailKey = ValueKey('plugin-update-available');
const updateButtonKey = ValueKey('plugin-update-button');
const updateUnsignedNoteKey = ValueKey('plugin-update-unsigned-note');
const checkForUpdatesKey = ValueKey('plugin-check-for-updates');
const checkingKey = ValueKey('plugin-check-busy');
const updateChecksSwitchKey = ValueKey('plugin-update-checks-switch');
const updateResultKey = ValueKey('plugin-update-result');
const updatedByHandKey = ValueKey('plugin-update-by-hand');

class PluginUpdateSection extends ConsumerStatefulWidget {
  const PluginUpdateSection({
    super.key,
    required this.pluginId,
    required this.pluginName,
  });

  final String pluginId;
  final String pluginName;

  @override
  ConsumerState<PluginUpdateSection> createState() =>
      _PluginUpdateSectionState();
}

class _PluginUpdateSectionState extends ConsumerState<PluginUpdateSection> {
  var _checking = false;
  var _updating = false;
  String? _message;

  Future<void> _check() async {
    final port = ref.read(pluginUpdatePortProvider);
    if (port == null || _checking) return;
    setState(() {
      _checking = true;
      _message = null;
    });
    String message;
    try {
      message = (await port.checkForUpdates(widget.pluginId)).message;
    } on Object {
      message = updateCouldNotCheckMessage;
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _message = message;
    });
  }

  Future<void> _update() async {
    final port = ref.read(pluginUpdatePortProvider);
    if (port == null || _updating) return;
    final consent = ref.read(pluginConsentHookProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final builtIn =
        ref.read(pluginUpdateProvider(widget.pluginId))?.kind ==
        PluginUpdateKind.bundled;
    setState(() {
      _updating = true;
      _message = null;
    });
    var updated = false;
    String message;
    try {
      final result = await port.applyUpdate(widget.pluginId, consent);
      updated = result.updated;
      message = result.message;
    } on Object {
      message = 'The plugin could not be updated. Nothing was changed.';
    }
    if (builtIn && updated) {
      // The card goes away with the last thing it offered.
      messenger
        ?..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
    if (!mounted) return;
    setState(() {
      _updating = false;
      _message = message;
    });
  }

  Future<void> _setChecks(bool on) async {
    final port = ref.read(pluginUpdatePortProvider);
    if (port == null) return;
    var done = false;
    try {
      done = await port.setUpdateChecks(widget.pluginId, enabled: on);
    } on Object {
      done = false;
    }
    if (!mounted || done) return;
    setState(() => _message = updateSwitchFailedMessage);
  }

  @override
  Widget build(BuildContext context) {
    final info = ref.watch(pluginUpdateProvider(widget.pluginId));
    if (info == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final muted = theme.textTheme.bodySmall?.copyWith(color: palette.muted);

    final children = <Widget>[];
    if (info.kind == PluginUpdateKind.byHand) {
      children.add(
        Text(
          updatesByHandNotice,
          key: updatedByHandKey,
          style: theme.textTheme.bodyMedium,
        ),
      );
    } else {
      final version = info.availableVersion;
      if (version != null) {
        children.add(
          Semantics(
            container: true,
            label:
                '$updateAvailableLabel. ${updateAvailableVersionLine(version)}',
            excludeSemantics: true,
            child: Column(
              key: updateAvailableDetailKey,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.system_update_alt,
                      size: 20,
                      color: palette.accent,
                    ),
                    const SizedBox(width: GolpoSpacing.md),
                    Flexible(
                      child: Text(
                        updateAvailableLabel,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: palette.accent,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  updateAvailableVersionLine(version),
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        );
        if (info.fullConsent) {
          children.add(
            Padding(
              padding: const EdgeInsets.only(top: GolpoSpacing.sm),
              child: Text(
                updateUnsignedNote,
                key: updateUnsignedNoteKey,
                style: muted,
              ),
            ),
          );
        }
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.md),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                key: updateButtonKey,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(_minTarget, _minTarget),
                ),
                onPressed: _updating ? null : () => unawaited(_update()),
                child: _updating
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : Text(
                        updateButtonLabel,
                        semanticsLabel:
                            '$updateButtonLabel ${widget.pluginName}',
                      ),
              ),
            ),
          ),
        );
        if (info.kind == PluginUpdateKind.link) {
          children.add(const SizedBox(height: GolpoSpacing.lg));
        }
      }
      if (info.kind == PluginUpdateKind.link) {
        children.add(
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: checkForUpdatesKey,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(_minTarget, _minTarget),
              ),
              onPressed: _checking || !info.checksOn
                  ? null
                  : () => unawaited(_check()),
              icon: _checking
                  ? const SizedBox(
                      key: checkingKey,
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : const Icon(Icons.refresh),
              label: Text(
                _checking ? checkingForUpdatesLabel : checkForUpdatesLabel,
              ),
            ),
          ),
        );
        children.add(const SizedBox(height: GolpoSpacing.md));
        children.add(
          Semantics(
            container: true,
            label: updateChecksSwitchLabel,
            toggled: info.checksOn,
            excludeSemantics: true,
            onTap: () => unawaited(_setChecks(!info.checksOn)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _minTarget),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          updateChecksSwitchLabel,
                          style: theme.textTheme.bodyLarge,
                        ),
                        Text(
                          info.checksOn
                              ? updateChecksSwitchHint
                              : updateChecksOffHint,
                          style: muted,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: GolpoSpacing.md),
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: _minTarget,
                      minHeight: _minTarget,
                    ),
                    child: Switch(
                      key: updateChecksSwitchKey,
                      value: info.checksOn,
                      onChanged: (on) => unawaited(_setChecks(on)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
    }
    final message = _message;
    if (message != null) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: GolpoSpacing.md),
          child: Semantics(
            liveRegion: true,
            container: true,
            child: Text(
              message,
              key: updateResultKey,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      key: updateSectionKey,
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(GolpoSpacing.xxl),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GolpoSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}
