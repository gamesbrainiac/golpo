import 'package:golpo_plugin_host/golpo_plugin_host.dart';

// Every word the plugin log screens show, announce, copy or export, and the
// export format. The entries come from the host store already redacted;
// nothing here changes a message or field, and an address is only ever a part
// of the one the entry holds.

const logScreenTitle = 'Activity log';
const logBackLabel = 'Back';
const logExportLabel = 'Export log';
const logEmptyText = 'Nothing has been logged yet';
const logLoadFailedText = "Couldn't read the log. Try again later.";
const logExportEmptyText = 'There is nothing to export yet';
const logExportFailedText = "Couldn't save the log. Try again.";
const logExportSavedText = 'Log saved';

// Narrowing the list.

/// What the list shows.
enum LogFilter { all, requests, failed }

String logFilterLabel(LogFilter filter, int count) => switch (filter) {
  LogFilter.all => 'All ($count)',
  LogFilter.requests => 'Requests ($count)',
  LogFilter.failed => 'Failed requests ($count)',
};

/// Under the choices while only failed requests are listed.
const logFailedMeaning =
    'Failed means: refused, no usable answer, or a status of 400 and up. '
    'Requests that were cancelled are not listed.';

/// Said in the place of an empty list.
String logNothingListedText(LogFilter filter) => switch (filter) {
  LogFilter.all => logEmptyText,
  LogFilter.requests => 'This plugin has not made any requests yet',
  LogFilter.failed => 'No failed requests',
};

/// The button that shows what was logged while the reader was further down.
String logNewEntriesLabel(int count) =>
    count == 1 ? 'Show 1 new entry' : 'Show $count new entries';

// The options: detailed log, export, clear.

const logOptionsTitle = 'Log options';

/// Under the title of the options, so the state shows while they are closed.
String logOptionsSummary(DateTime? detailedUntil) => detailedUntil == null
    ? 'Detailed log, export and clear'
    : 'Detailed log is on until ${logTimeText(detailedUntil)}';

const logDetailedTitle = 'Detailed log';

String logDetailedState(DateTime? until) =>
    until == null ? 'Off' : 'On until ${logTimeText(until)}';

final logDetailedMeaning =
    'Adds headers and the beginning of the contents to each new request of '
    'this plugin. They may hold personal data. It ends by itself after '
    '${requestLogDetailDuration.inHours} hours; what was logged stays until '
    'you clear the log or newer entries replace it.';
const logDetailedFailedText = "Couldn't change the detailed log. Try again.";

const logExportNote =
    'The file holds every entry, also those not listed now. Addresses in it '
    'can show what was searched for.';

const logClearLabel = 'Clear log';
const logClearTitle = 'Clear this log?';
const logClearBody =
    'This removes all messages and requests from the activity log of this '
    'plugin. The plugin, its settings and your books stay as they are. It '
    'cannot be undone.';
const logClearedText = 'Log cleared';
const logClearFailedText = "Couldn't clear the log. Try again.";
const logCancelLabel = 'Cancel';

// The warning before anything of the detailed log leaves the app.

const logPersonalTitle = 'This may hold personal data';
const logPersonalBody =
    'It holds headers and contents from the detailed log. They can show what '
    'was searched for, names or other personal data. Golpo hides the keys and '
    'passwords it can recognise, but not everything that is private. Read it '
    'before you send it to anybody.';
const logPersonalExportLabel = 'Export';
const logPersonalCopyLabel = 'Copy';

// One entry.

const logRequestTitle = 'Request';
const logMessageTitle = 'Message';
const logCopyLabel = 'Copy entry';
const logCopiedText = 'Entry copied';
const logCopyFailedText = "Couldn't copy the entry. Try again.";
const logEntryGoneText = 'This entry is no longer in the log';
const logOpenHint = 'show all details';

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

/// "Call 12, search", "Call 12", "Starting up", or who else wrote or made it.
String logOriginText(StoredPluginLog e) {
  if (e.fromHost && !e.isRequest) return 'From Golpo';
  final call = e.callId;
  final entry = e.entryPoint;
  if (call == null) {
    return entry ?? (e.isRequest ? 'Made by Golpo' : 'Starting up');
  }
  return entry == null ? 'Call $call' : 'Call $call, $entry';
}

/// What a screen reader says for one entry: level, time, then message. For a
/// request: outcome, address, status and duration, cause, time.
String logEntrySpoken(StoredPluginLog e, [PluginRequestInfo? info]) =>
    info == null
    ? '${logLevelLabel(e.level)}, ${logTimeText(e.time)}, '
          '${logOriginText(e)}, ${e.message}'
    : [
        logOutcomeLabel(info),
        '${info.method} ${logShortAddress(info)}',
        logRequestGlance(info),
        ?logRequestCause(info),
        logTimeText(e.time),
      ].join(', ');

// ---------------------------------------------------------------------------
// Requests.

/// How a request ended.
enum LogOutcome { answered, redirected, refused, failed, cancelled }

LogOutcome logOutcomeOf(PluginRequestInfo info) {
  if (info.stage == RequestStage.refused) return LogOutcome.refused;
  if (info.failed) return LogOutcome.failed;
  if (info.stage == RequestStage.cancelled) return LogOutcome.cancelled;
  return const {301, 302, 303, 307, 308}.contains(info.status)
      ? LogOutcome.redirected
      : LogOutcome.answered;
}

String logOutcomeLabel(PluginRequestInfo info) => switch (logOutcomeOf(info)) {
  // Without a status Golpo only knows that nothing went wrong.
  LogOutcome.answered => info.status == null ? 'Done' : 'Answered',
  LogOutcome.redirected => 'Redirected',
  LogOutcome.refused => 'Refused by Golpo',
  LogOutcome.failed => 'Failed',
  LogOutcome.cancelled => 'Cancelled',
};

/// Host and path of the address as the entry has it: without `https://`, and
/// with `?…` in the place of a query, which the details show.
String logShortAddress(PluginRequestInfo info) {
  const https = 'https://';
  final url = info.url;
  final rest = url.startsWith(https) ? url.substring(https.length) : url;
  final end = rest.indexOf(RegExp('[?#]'));
  return end < 0 ? rest : '${rest.substring(0, end)}?…';
}

/// "Status 404, 1.5 s, cover, 3 times in a row".
String logRequestGlance(PluginRequestInfo info) => [
  if (info.status case final status?) 'Status $status' else _noStatus(info),
  if (info.duration case final time?) _duration(time),
  if (info.purpose != RequestPurpose.fetch) _purpose(info).toLowerCase(),
  if (info.hop > 0) 'redirect ${info.hop}',
  if (info.count > 1) '${info.count} times in a row',
].join(', ');

String _noStatus(PluginRequestInfo info) {
  final stage = info.stage;
  if (stage != null && stage.nothingSent) return 'Nothing was sent';
  if (stage == RequestStage.waiting) return 'No answer';
  return 'Status not known';
}

/// Why the request ended as it did, in words, or null when there is nothing
/// to explain.
String? logRequestCause(PluginRequestInfo info) {
  final detail = info.detail;
  if (detail != null) return detail;
  final stage = info.stage;
  if (stage != null) return _stage(stage);
  final status = info.status ?? 0;
  // not-a-limit: HTTP statuses that report an error (RFC 9110)
  return status < 400 ? null : _statusCause(status);
}

String _statusCause(int status) => switch (status) {
  400 => 'The server did not understand the request (bad request)',
  401 => 'The server wants a valid sign-in or key (unauthorized)',
  403 => 'The server does not allow this request (forbidden)',
  404 => 'The server has nothing at this address (not found)',
  405 => 'The server does not accept this method here (method not allowed)',
  408 => 'The server stopped waiting for the request (request timeout)',
  410 => 'What was at this address is gone for good (gone)',
  429 => 'The server got too many requests and asks to wait',
  >= 500 => 'The server has a problem of its own (server error)',
  _ => 'The server answered with an error',
};

/// Where a request ended.
String _stage(RequestStage stage) => switch (stage) {
  RequestStage.refused => 'Golpo refused it before anything was sent',
  RequestStage.queue => 'It never got its turn; nothing was sent',
  RequestStage.lookup => 'While the host name was looked up; nothing was sent',
  RequestStage.connect => 'While connecting; nothing was sent',
  RequestStage.tls => 'While the connection was secured; nothing was sent',
  RequestStage.waiting => 'While waiting for the answer',
  RequestStage.reading => 'While the answer was read or used',
  RequestStage.size => 'The answer was larger than Golpo allows',
  RequestStage.cancelled => 'It was stopped because nobody needed it any more',
};

String _purpose(PluginRequestInfo info) => switch (info.purpose) {
  RequestPurpose.fetch => 'Request of the plugin',
  RequestPurpose.signIn => 'Sign-in',
  RequestPurpose.cover => 'Cover',
  RequestPurpose.sample => 'Sample',
  RequestPurpose.download => switch (info.file) {
    final file? => 'Audiobook file $file',
    null => 'Audiobook file',
  },
  RequestPurpose.text => 'Text file',
};

/// "340 ms", "1.5 s".
String _duration(Duration time) {
  final ms = time.inMilliseconds;
  return ms < Duration.millisecondsPerSecond
      ? '$ms ms'
      : '${(ms / Duration.millisecondsPerSecond).toStringAsFixed(1)} s';
}

/// "1,200 bytes".
String _bytes(int n) {
  final digits = '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
  return n == 1 ? '1 byte' : '$digits bytes';
}

// ---------------------------------------------------------------------------
// An entry in full: the same parts on the screen and in a copy.

/// One named value of an entry.
typedef LogField = ({String label, String value});

/// Some fields under a heading; the first section has none. [text] is a body
/// or a sentence, in the place of fields.
final class LogSection {
  const LogSection({this.title, this.fields = const [], this.text});

  final String? title;
  final List<LogField> fields;
  final String? text;
}

/// Everything [e] holds. Of a request first address, status, duration and
/// cause. Times are the device's own, or UTC with [utc].
List<LogSection> logEntrySections(StoredPluginLog e, {bool utc = false}) {
  String at(DateTime time) =>
      utc ? time.toUtc().toIso8601String() : logTimeText(time);
  final info = PluginRequestInfo.of(e);
  if (info == null) {
    return [
      LogSection(
        fields: [
          (label: 'Message', value: e.message),
          (label: 'Level', value: logLevelLabel(e.level)),
          (label: 'Time', value: at(e.time)),
          (label: 'From', value: logOriginText(e)),
          if (e.fieldsJson case final fields?) (label: 'Fields', value: fields),
        ],
      ),
    ];
  }
  final folded = info.count > 1;
  return [
    LogSection(
      fields: [
        (label: 'Address', value: info.url),
        (
          label: 'Status',
          value: '${info.status ?? _noStatus(info)} (${logOutcomeLabel(info)})',
        ),
        (
          label: folded ? 'Duration of the last one' : 'Duration',
          value: switch (info.duration) {
            final time? => _duration(time),
            null => 'Not known',
          },
        ),
        if (logRequestCause(info) case final cause?)
          (label: info.failed ? 'Cause' : 'Explanation', value: cause),
      ],
    ),
    LogSection(
      title: 'About this request',
      fields: [
        (label: 'Method', value: info.method),
        (label: 'Purpose', value: _purpose(info)),
        if (info.params case final names?)
          (label: 'Names of the address parameters', value: names),
        if (info.hop > 0)
          (
            label: 'Redirect',
            value: 'Number ${info.hop} after the first address',
          ),
        (label: folded ? 'First one ended' : 'Ended', value: at(e.time)),
        if (folded) (label: 'Times in a row', value: '${info.count}'),
        if (info.until case final until? when folded)
          (label: 'Last one ended', value: at(until)),
        (label: 'Asked in', value: logOriginText(e)),
        if (info.contentType case final type?)
          (label: 'Content type of the answer', value: type),
        (label: 'Sent', value: _bytes(info.sent)),
        (label: 'Received', value: _bytes(info.received)),
        if (info.stage case final stage?)
          (label: 'Where it ended', value: _stage(stage)),
        if (info.cause case final code?)
          (
            label: 'Codes for the developer',
            value: '${info.stage?.id ?? 'no stage'}, $code',
          ),
      ],
    ),
    ..._detailSections(info),
  ];
}

List<LogSection> _detailSections(PluginRequestInfo info) {
  const title = 'Headers and contents';
  if (!info.isDetailed) {
    final String why;
    if (info.stage?.nothingSent ?? false) {
      why = 'There are none, because nothing was sent.';
    } else if (info.purpose != RequestPurpose.fetch &&
        info.purpose != RequestPurpose.signIn) {
      why = 'Golpo never keeps them for this kind of request.';
    } else if (info.requestBodyNote != null || info.responseBodyNote != null) {
      why = 'Left out, because together they are too large for the log.';
    } else {
      why =
          'Not kept. To see them for new requests, turn on the detailed log '
          'under $logOptionsTitle and let the plugin try again.';
    }
    return [LogSection(title: title, text: why)];
  }
  return [
    _headers('Headers sent', info.requestHeaders),
    _headers('Headers of the answer', info.responseHeaders),
    LogSection(
      title: 'Contents sent',
      text:
          info.requestBody ??
          _noBody(
            info.requestBodyNote,
            info.sent == 0 ? 'Nothing: the request had no contents.' : null,
          ),
    ),
    LogSection(
      title: 'Contents of the answer',
      text:
          info.responseBody ??
          _noBody(
            info.responseBodyNote,
            info.received == 0 ? 'Nothing: no contents arrived.' : null,
          ),
    ),
  ];
}

LogSection _headers(String title, Map<String, List<String>>? headers) =>
    headers == null || headers.isEmpty
    ? LogSection(title: title, text: 'None')
    : LogSection(
        title: title,
        fields: [
          for (final MapEntry(:key, :value) in headers.entries)
            for (final v in value) (label: key, value: v),
        ],
      );

/// Why a body is missing, in plain words.
String _noBody(String? note, String? nothing) => switch (note) {
  RequestBodyNote.signIn =>
    'Left out, because this request is part of a sign-in.',
  RequestBodyNote.secret =>
    'Left out, because the request or its answer holds a secret, such as a '
        'key or a password.',
  RequestBodyNote.binary =>
    'Left out, because it is not text (for example a picture).',
  RequestBodyNote.tooLarge =>
    'Left out, because it is too large to be checked for secrets or to be '
        'stored.',
  null => nothing ?? 'Not kept, because it was not read to its end.',
  _ => 'Left out ($note).',
};

/// Whether [e] holds headers or contents of the detailed log.
bool logEntryIsDetailed(StoredPluginLog e) =>
    PluginRequestInfo.of(e)?.isDetailed ?? false;

/// [e] as the text that is copied: a line for each field, times in UTC.
String logEntryCopyText(StoredPluginLog e) {
  final b = StringBuffer('Golpo plugin log entry: ${e.pluginId}\n');
  for (final section in logEntrySections(e, utc: true)) {
    if (section.title case final title?) b.write('\n$title\n');
    for (final (:label, :value) in section.fields) {
      b.write('$label: $value\n');
    }
    if (section.text case final text?) b.write('$text\n');
  }
  return b.toString();
}

/// The file name offered to the save dialog.
String logExportFileName(String pluginId) => 'golpo-$pluginId-log.txt';

/// The exported text: one line per entry, oldest first (the order [entries]
/// is in). Times are UTC so a shared log reads the same everywhere. A line
/// ends with all fields of its entry as JSON, so a request has its headers
/// and contents there and the file can be searched line by line.
String logExportText(String pluginId, List<StoredPluginLog> entries) {
  final b = StringBuffer('Golpo plugin log: $pluginId\n');
  for (final e in entries) {
    b
      ..write(e.time.toUtc().toIso8601String())
      ..write(' ')
      ..write(e.level.name.toUpperCase())
      ..write(e.isRequest ? ' Request: ' : ' ')
      ..write(logOriginText(e))
      ..write(' ')
      ..write(e.message.replaceAll('\n', r'\n').replaceAll('\r', r'\r'));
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
