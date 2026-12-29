/// One entry of a plugin's activity log in full (log-plugin-requests;
/// plugin-management spec, "Requests in the activity log": "Entry opened in
/// full"). Every line wraps at any text size, and a screen reader reads each
/// field as one node in the order shown: address, status, duration, cause,
/// then the rest.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/log/log_dialogs.dart';
import 'package:golpo/features/plugins/log/plugin_log_text.dart';
import 'package:golpo/features/plugins/providers/plugin_log_port.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

const logEntryBackKey = ValueKey('plugin-log-entry-back');
const logEntryCopyKey = ValueKey('plugin-log-entry-copy');
const logEntryListKey = ValueKey('plugin-log-entry-list');

const double _maxContentWidth = 720;

/// Opens [entry], as the store returned it.
Future<void> showLogEntry(BuildContext context, StoredPluginLog entry) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => LogEntryScreen(entry: entry)),
    );

class LogEntryScreen extends ConsumerStatefulWidget {
  const LogEntryScreen({super.key, required this.entry});

  final StoredPluginLog entry;

  @override
  ConsumerState<LogEntryScreen> createState() => _LogEntryScreenState();
}

class _LogEntryScreenState extends ConsumerState<LogEntryScreen> {
  /// The entry as it was last read; it stays when the log drops it.
  late StoredPluginLog _entry = widget.entry;
  bool _copying = false;

  Future<void> _copy() async {
    if (_copying) return;
    setState(() => _copying = true);
    final port = ref.read(pluginLogPortProvider);
    Future<StoredPluginLog?> read() =>
        port.readLogEntry(_entry.pluginId, _entry.id);
    String? message;
    try {
      // Read again, so that a secret learned meanwhile is hidden.
      var entry = await read();
      var agreed = true;
      if (entry != null && logEntryIsDetailed(entry)) {
        if (!mounted) return;
        agreed = await confirmPersonalCopy(context);
        if (agreed) entry = await read();
      }
      if (entry == null) {
        message = logEntryGoneText;
      } else if (agreed) {
        await Clipboard.setData(ClipboardData(text: logEntryCopyText(entry)));
        message = logCopiedText;
      }
    } on Object {
      message = logCopyFailedText;
    }
    if (!mounted) return;
    setState(() => _copying = false);
    if (message == null) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final log = ref.watch(pluginLogEntriesProvider(_entry.pluginId)).value;
    _entry = log?.where((e) => e.id == _entry.id).firstOrNull ?? _entry;
    final sections = logEntrySections(_entry);
    return Scaffold(
      body: PlaceholderScreen(
        title: _entry.isRequest ? logRequestTitle : logMessageTitle,
        leading: IconButton(
          key: logEntryBackKey,
          tooltip: logBackLabel,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        trailing: IconButton(
          key: logEntryCopyKey,
          tooltip: logCopyLabel,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: const Icon(Icons.copy),
          onPressed: _copying ? null : () => unawaited(_copy()),
        ),
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _maxContentWidth),
                child: CoveredListView(
                  key: logEntryListKey,
                  children: [
                    for (final section in sections) ..._section(section),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _section(LogSection section) {
    final theme = Theme.of(context);
    return [
      if (section.title case final title?)
        Padding(
          padding: const EdgeInsets.only(top: GolpoSpacing.xl),
          child: Semantics(
            header: true,
            child: Text(title, style: theme.textTheme.titleMedium),
          ),
        ),
      for (final field in section.fields) _Field(field),
      if (section.text case final text?)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.sm),
          child: Text(text, style: theme.textTheme.bodyMedium),
        ),
    ];
  }
}

class _Field extends StatelessWidget {
  const _Field(this.field);

  final LogField field;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              field.label,
              style: theme.textTheme.bodySmall?.copyWith(color: palette.muted),
            ),
            Text(field.value, style: theme.textTheme.bodyLarge),
          ],
        ),
      ),
    );
  }
}
