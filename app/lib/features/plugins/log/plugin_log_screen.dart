/// The per-plugin log viewer with export (task 6.9 of add-plugin-runtime;
/// plugin-sandbox spec, "Per-plugin structured logs": "Log viewer is
/// accessible"; plugin-management spec, "Requests in the activity log").
///
/// The list is lazy (up to 1,500 entries), each entry is one semantics node
/// that opens it in full, and every line wraps at any text scale. At the top
/// the list follows the log; once the reader has scrolled, new entries wait
/// behind a button and nothing moves (`LogItems`). Entries are shown exactly
/// as the host store returns them (already redacted); export asks the store
/// again, so a secret registered meanwhile is hidden there too.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/plugins/host/host_plugin_port.dart';
import 'package:golpo/features/plugins/list/plugin_list_text.dart';
import 'package:golpo/features/plugins/log/log_dialogs.dart';
import 'package:golpo/features/plugins/log/log_entry_screen.dart';
import 'package:golpo/features/plugins/log/log_exporter.dart';
import 'package:golpo/features/plugins/log/log_items.dart';
import 'package:golpo/features/plugins/log/log_options.dart';
import 'package:golpo/features/plugins/log/plugin_log_text.dart';
import 'package:golpo/features/plugins/providers/plugin_log_port.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

const logBackKey = ValueKey('plugin-log-back');
const logListKey = ValueKey('plugin-log-list');
const logEmptyKey = ValueKey('plugin-log-empty');
const logNewEntriesKey = ValueKey('plugin-log-new-entries');

/// Key of the choice that lists [filter].
ValueKey<String> logFilterKey(LogFilter filter) =>
    ValueKey('plugin-log-filter-${filter.name}');

/// Key of the row of entry [id].
ValueKey<String> logRowKey(int id) => ValueKey('log-$id');

const double _minTarget = 48;
const double _maxContentWidth = 720;

/// Room under the last row for the button that floats over it, at 100% text.
const double _floatingRoom = 64;

class PluginLogScreen extends ConsumerStatefulWidget {
  const PluginLogScreen({super.key, required this.pluginId});

  final String pluginId;

  @override
  ConsumerState<PluginLogScreen> createState() => _PluginLogScreenState();
}

class _PluginLogScreenState extends ConsumerState<PluginLogScreen> {
  final _items = LogItems();
  final _scroll = ScrollController();
  LogFilter _filter = LogFilter.all;
  bool _exporting = false;
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    final away = _scroll.offset > 0;
    if (away == _items.isHeld) return;
    setState(away ? _items.hold : _items.follow);
  }

  void _choose(LogFilter filter) => setState(() {
    _filter = filter;
    // The list changes anyway: from here on it holds the newest.
    final held = _items.isHeld;
    _items.follow();
    if (held) _items.hold();
  });

  void _showNewest() {
    setState(_items.follow);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _say(String text) {
    if (!mounted) return;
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
      var entries = await port.exportLog(widget.pluginId);
      var agreed = true;
      if (entries.any(logEntryIsDetailed)) {
        if (!mounted) return;
        agreed = await confirmPersonalExport(context);
        // Read again: the question may have been open for a while.
        if (agreed) entries = await port.exportLog(widget.pluginId);
      }
      if (entries.isEmpty) {
        message = logExportEmptyText;
      } else if (agreed) {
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

  Future<void> _clear() async {
    if (_clearing) return;
    setState(() => _clearing = true);
    String? message;
    try {
      if (await confirmClearLog(context)) {
        await ref.read(pluginLogPortProvider).clearLog(widget.pluginId);
        message = logClearedText;
      }
    } on Object {
      message = logClearFailedText;
    }
    if (!mounted) return;
    setState(() => _clearing = false);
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
    final log = entries.value;
    if (log != null) {
      _items.update(log);
      return _list();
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

  Widget _list() {
    final counts = {for (final f in LogFilter.values) f: 0};
    final listed = <LogItem>[];
    for (final item in _items.shown) {
      for (final f in LogFilter.values) {
        if (!item.isListedBy(f)) continue;
        counts[f] = counts[f]! + 1;
        if (f == _filter) listed.add(item);
      }
    }
    final newer = _items.newer(_filter);
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Stack(
      children: [
        CoveredScrollView(
          key: logListKey,
          controller: _scroll,
          slivers: [
            SliverToBoxAdapter(
              child: LogOptions(
                pluginId: widget.pluginId,
                onExport: _exporting ? null : () => unawaited(_export()),
                onClear: _clearing ? null : () => unawaited(_clear()),
                say: _say,
              ),
            ),
            SliverToBoxAdapter(
              child: _Filters(
                selected: _filter,
                counts: counts,
                onSelected: _choose,
              ),
            ),
            if (_filter == LogFilter.failed)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: GolpoSpacing.sm,
                  ),
                  child: Text(
                    logFailedMeaning,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: palette.muted,
                    ),
                  ),
                ),
              ),
            if (listed.isEmpty)
              SliverToBoxAdapter(child: _Message(logNothingListedText(_filter)))
            else
              SliverList.builder(
                itemCount: listed.length,
                itemBuilder: (context, i) => _LogRow(
                  key: logRowKey(listed[i].id),
                  item: listed[i],
                  onOpen: () =>
                      unawaited(showLogEntry(context, listed[i].entry)),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.textScalerOf(context).scale(_floatingRoom),
              ),
            ),
          ],
        ),
        if (newer > 0)
          // Over the list, so that it does not push the entries down.
          Positioned(
            left: 0,
            right: 0,
            bottom: GolpoSpacing.sm + MediaQuery.paddingOf(context).bottom,
            child: Center(
              child: FilledButton.icon(
                key: logNewEntriesKey,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(_minTarget, _minTarget),
                ),
                icon: const Icon(Icons.arrow_upward),
                label: Text(logNewEntriesLabel(newer)),
                onPressed: _showNewest,
              ),
            ),
          ),
      ],
    );
  }
}

/// All, requests or failed requests, each with how many there are.
class _Filters extends StatelessWidget {
  const _Filters({
    required this.selected,
    required this.counts,
    required this.onSelected,
  });

  final LogFilter selected;
  final Map<LogFilter, int> counts;
  final void Function(LogFilter filter) onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Wrap(
      spacing: GolpoSpacing.md,
      children: [
        for (final filter in LogFilter.values)
          ChoiceChip(
            key: logFilterKey(filter),
            selected: filter == selected,
            // The default selected fill leaves the label hard to read.
            selectedColor: scheme.primary,
            checkmarkColor: scheme.onPrimary,
            labelStyle: filter == selected
                ? theme.textTheme.labelLarge?.copyWith(color: scheme.onPrimary)
                : null,
            label: Text(logFilterLabel(filter, counts[filter]!)),
            onSelected: (_) => onSelected(filter),
          ),
      ],
    );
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

class _LogRow extends StatelessWidget {
  const _LogRow({super.key, required this.item, required this.onOpen});

  final LogItem item;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final entry = item.entry;
    final info = item.request;
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final muted = theme.textTheme.bodySmall?.copyWith(color: palette.muted);
    final (icon, bad) = info == null
        ? switch (entry.level) {
            PluginLogLevel.error => (Icons.error_outline, true),
            PluginLogLevel.warn => (Icons.warning_amber, false),
            _ => (null, false),
          }
        : switch (logOutcomeOf(info)) {
            LogOutcome.answered => (Icons.check, false),
            LogOutcome.redirected => (Icons.turn_right, false),
            LogOutcome.refused => (Icons.block, true),
            LogOutcome.failed => (Icons.error_outline, true),
            LogOutcome.cancelled => (Icons.close, false),
          };
    final color = bad ? palette.danger : palette.muted;
    final outcome = info == null
        ? logLevelLabel(entry.level)
        : logOutcomeLabel(info);
    final cause = info == null ? null : logRequestCause(info);
    return Semantics(
      container: true,
      button: true,
      label: logEntrySpoken(entry, info),
      onTapHint: logOpenHint,
      onTap: onOpen,
      excludeSemantics: true,
      child: InkWell(
        onTap: onOpen,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _minTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.sm),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (icon != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                right: GolpoSpacing.xs,
                              ),
                              child: Icon(icon, size: 16, color: color),
                            ),
                          Expanded(
                            child: Text(
                              '$outcome  ${logTimeText(entry.time)}',
                              style: muted?.copyWith(
                                color: color,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (info == null) ...[
                        Text(entry.message, style: theme.textTheme.bodyMedium),
                        Text(logOriginText(entry), style: muted),
                      ] else ...[
                        Text(
                          '${info.method} ${logShortAddress(info)}',
                          style: theme.textTheme.bodyMedium,
                        ),
                        Text(logRequestGlance(info), style: muted),
                        if (cause != null)
                          Text(cause, style: theme.textTheme.bodyMedium),
                      ],
                    ],
                  ),
                ),
                ExcludeSemantics(
                  child: Icon(Icons.chevron_right, color: palette.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
