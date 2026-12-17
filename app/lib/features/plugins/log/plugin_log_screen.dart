/// The per-plugin log viewer with export (task 6.9 of add-plugin-runtime;
/// plugin-sandbox spec, "Per-plugin structured logs": "Log viewer is
/// accessible").
///
/// The list is lazy (up to 1,000 entries), each entry is one semantics node
/// that reads level, time, origin and message, and every line wraps at any
/// text scale. Entries are shown exactly as the host store returns them
/// (already redacted); export asks the store again, so a secret registered
/// meanwhile is hidden there too.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/plugins/host/host_plugin_port.dart';
import 'package:golpo/features/plugins/list/plugin_list_text.dart';
import 'package:golpo/features/plugins/log/log_exporter.dart';
import 'package:golpo/features/plugins/log/plugin_log_text.dart';
import 'package:golpo/features/plugins/providers/plugin_log_port.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

const logBackKey = ValueKey('plugin-log-back');
const logExportKey = ValueKey('plugin-log-export');
const logListKey = ValueKey('plugin-log-list');
const logEmptyKey = ValueKey('plugin-log-empty');

const double _minTarget = 48;
const double _maxContentWidth = 720;

class PluginLogScreen extends ConsumerStatefulWidget {
  const PluginLogScreen({super.key, required this.pluginId});

  final String pluginId;

  @override
  ConsumerState<PluginLogScreen> createState() => _PluginLogScreenState();
}

class _PluginLogScreenState extends ConsumerState<PluginLogScreen> {
  bool _exporting = false;

  void _say(String text) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _export() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    final port = ref.read(pluginLogPortProvider);
    final exporter = ref.read(pluginLogExporterProvider);
    String? message;
    try {
      final entries = await port.exportLog(widget.pluginId);
      if (entries.isEmpty) {
        message = logExportEmptyText;
      } else {
        final text = logExportText(widget.pluginId, entries);
        final saved = await exporter.save(
          fileName: logExportFileName(widget.pluginId),
          bytes: Uint8List.fromList(utf8.encode(text)),
        );
        if (saved) message = logExportSavedText;
      }
    } on Object {
      message = logExportFailedText;
    }
    if (!mounted) return;
    setState(() => _exporting = false);
    if (message != null) _say(message);
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(pluginLogEntriesProvider(widget.pluginId));
    return PlaceholderScreen(
      title: logScreenTitle,
      leading: IconButton(
        key: logBackKey,
        tooltip: logBackLabel,
        constraints: const BoxConstraints(
          minWidth: _minTarget,
          minHeight: _minTarget,
        ),
        icon: const Icon(Icons.arrow_back),
        onPressed: () => context.pop(),
      ),
      trailing: IconButton(
        key: logExportKey,
        tooltip: logExportLabel,
        constraints: const BoxConstraints(
          minWidth: _minTarget,
          minHeight: _minTarget,
        ),
        icon: const Icon(Icons.ios_share),
        onPressed: _exporting ? null : () => unawaited(_export()),
      ),
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxContentWidth),
              child: _body(entries),
            ),
          ),
        ),
      ],
    );
  }

  Widget _body(AsyncValue<List<StoredPluginLog>> entries) {
    final list = entries.value;
    if (list != null) {
      return list.isEmpty ? const _Message(logEmptyText) : _LogList(list);
    }
    if (entries.hasError) {
      final reason = pluginHostUnavailableReason(entries.error!);
      return _Message(
        reason == null
            ? logLoadFailedText
            : '$pluginsCouldNotStartTitle. $reason',
      );
    }
    return const Center(child: CircularProgressIndicator());
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(GolpoSpacing.xl),
    child: Semantics(liveRegion: true, child: Text(text, key: logEmptyKey)),
  );
}

class _LogList extends StatelessWidget {
  const _LogList(this.entries);

  final List<StoredPluginLog> entries;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      key: logListKey,
      itemCount: entries.length,
      itemBuilder: (context, i) =>
          _LogRow(key: ValueKey('log-${entries[i].id}'), entry: entries[i]),
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({super.key, required this.entry});

  final StoredPluginLog entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final muted = theme.textTheme.bodySmall?.copyWith(color: palette.muted);
    final isProblem =
        entry.level == PluginLogLevel.error ||
        entry.level == PluginLogLevel.warn;
    final color = entry.level == PluginLogLevel.error
        ? palette.danger
        : palette.muted;
    return Semantics(
      container: true,
      label: logEntrySpoken(entry),
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _minTarget),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (isProblem)
                    Padding(
                      padding: const EdgeInsets.only(right: GolpoSpacing.xs),
                      child: Icon(
                        entry.level == PluginLogLevel.error
                            ? Icons.error_outline
                            : Icons.warning_amber,
                        size: 16,
                        color: color,
                      ),
                    ),
                  Expanded(
                    child: Text(
                      '${logLevelLabel(entry.level)}  '
                      '${logTimeText(entry.time)}',
                      style: muted?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              Text(entry.message, style: theme.textTheme.bodyMedium),
              Text(logOriginText(entry), style: muted),
            ],
          ),
        ),
      ),
    );
  }
}
