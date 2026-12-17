import 'package:golpo_plugin_host/golpo_plugin_host.dart';

// Every word the plugin log screen shows, announces or exports, and the
// export format. The entries come from the host store already redacted;
// nothing here changes a message or field.

const logScreenTitle = 'Activity log';
const logBackLabel = 'Back';
const logExportLabel = 'Export log';
const logEmptyText = 'Nothing has been logged yet';
const logLoadFailedText = "Couldn't read the log. Try again later.";
const logExportEmptyText = 'There is nothing to export yet';
const logExportFailedText = "Couldn't save the log. Try again.";
const logExportSavedText = 'Log saved';

String logLevelLabel(PluginLogLevel level) => switch (level) {
  PluginLogLevel.debug => 'Debug',
  PluginLogLevel.info => 'Info',
  PluginLogLevel.warn => 'Warning',
  PluginLogLevel.error => 'Error',
};

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _two(int n) => n.toString().padLeft(2, '0');

/// "17 Dec 14:03:22" in the device's time zone.
String logTimeText(DateTime time) {
  final t = time.toLocal();
  return '${t.day} ${_months[t.month - 1]} '
      '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';
}

/// "Call 12, search", "Call 12", "Starting up" or the empty string.
String logOriginText(StoredPluginLog e) {
  if (e.fromHost) return 'From Golpo';
  final call = e.callId;
  final entry = e.entryPoint;
  if (call == null) return entry ?? 'Starting up';
  return entry == null ? 'Call $call' : 'Call $call, $entry';
}

/// What a screen reader says for one entry: level, time, then message.
String logEntrySpoken(StoredPluginLog e) =>
    '${logLevelLabel(e.level)}, ${logTimeText(e.time)}, ${logOriginText(e)}, '
    '${e.message}';

/// The file name offered to the save dialog.
String logExportFileName(String pluginId) => 'golpo-$pluginId-log.txt';

/// The exported text: one line per entry, oldest first (the order [entries]
/// is in). Times are UTC so a shared log reads the same everywhere.
String logExportText(String pluginId, List<StoredPluginLog> entries) {
  final b = StringBuffer('Golpo plugin log: $pluginId\n');
  for (final e in entries) {
    b
      ..write(e.time.toUtc().toIso8601String())
      ..write(' ')
      ..write(e.level.name.toUpperCase())
      ..write(' ')
      ..write(logOriginText(e))
      ..write(' ')
      ..write(e.message.replaceAll('\n', r'\n'));
    final fields = e.fieldsJson;
    if (fields != null) {
      b
        ..write(' ')
        ..write(fields);
    }
    b.write('\n');
  }
  return b.toString();
}
