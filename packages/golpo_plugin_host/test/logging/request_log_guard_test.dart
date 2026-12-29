// Every place that makes a network request, in the host and in the app
// (log-plugin-requests design D1). One that makes a plugin's request must
// write its entry; the others are the app's own and say why.
library;

import 'dart:io';

import 'package:test/test.dart';

/// What starts a request: the secure client's request and the plain `dart:io`
/// client.
final _makes = RegExp(r'\b(SecureHttpRequest|HttpClient)\(');

/// The files whose requests belong to a plugin, and what shows that they
/// write entries.
const _forPlugins = <String, String>{
  'packages/golpo_plugin_host/lib/src/services/plugin_fetch_service.dart':
      'observer: trace',
  'packages/golpo_plugin_host/lib/src/enrichment/enrichment_cover_fetcher.dart':
      'observer: trace',
  'packages/golpo_plugin_host/lib/src/samples/sample_fetcher.dart':
      'observer: trace',
};

/// The files whose requests are not a plugin's, or that only build the
/// client; and why.
const _others = <String, String>{
  'packages/golpo_plugin_host/lib/src/services/secure_http_client.dart':
      'the client itself',
  'packages/golpo_plugin_host/lib/src/install/package_fetch.dart':
      'installing a package is the request of the app',
  'packages/golpo_plugin_host/lib/src/install/repo_resolver.dart':
      'finding a package in a repository is the request of the app',
  'packages/golpo_core/lib/src/downloads/io/secure_transfer_policy.dart':
      'the connections of the Dart transfer engine, wrapped (see below)',
  'packages/golpo_core/lib/src/downloads/io/http_range_engine.dart':
      'the Dart transfer engine, wrapped (see below)',
  'app/lib/features/updates/releases_transport.dart':
      'the update check of the app',
  'packages/golpo_core/lib/src/summaries/ai_server_client.dart':
      "the listener's own AI server, never for a plugin; no entry, because "
      'its address, texts and answers must not be logged',
};

void main() {
  final root = Directory.current.path.endsWith('golpo_plugin_host')
      ? Directory.current.parent.parent
      : Directory.current;

  Iterable<File> sources() sync* {
    for (final dir in [
      'packages/golpo_plugin_host/lib',
      'packages/golpo_core/lib',
      'app/lib',
    ]) {
      yield* Directory('${root.path}/$dir')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .where((f) => !f.path.contains('/src/testing/'));
    }
  }

  /// [text] without comments.
  String code(String text) =>
      text.split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');

  test('every transfer engine is wrapped where it is built', () {
    // The engines, and the interfaces and base classes they share.
    final declares = RegExp(
      r'class (\w+)[^{]*\b(?:extends|implements)\b[^{]*'
      r'\b\w*(?:TransferEngine|QueueAheadEngine|QueueAheadChannelEngine)\b',
    );
    final engines = {
      for (final file in sources())
        for (final m in declares.allMatches(code(file.readAsStringSync())))
          m[1]!,
    };
    expect(engines, {
      'NativeTransferEngine',
      'ChannelTransferEngine',
      'QueueAheadChannelEngine',
      'AndroidTransferEngine',
      'IosTransferEngine',
      'HttpRangeEngine',
      'QueueAheadEngine',
      'LoggedTransferEngine',
      '_LoggedQueueAheadEngine',
    });
    // The one place that gives a download manager its engine.
    final managers = [
      for (final file in sources())
        if (RegExp(
          r'(?<!class )\bDownloadManager\($',
          multiLine: true,
        ).hasMatch(code(file.readAsStringSync())))
          file.path.substring(root.path.length + 1),
    ]..sort();
    expect(managers, ['app/lib/features/downloads/downloads_composition.dart']);
    final composition = File('${root.path}/${managers.first}')
        .readAsStringSync();
    expect(composition, contains('LoggedTransferEngine(native ?? dartEngine!'));
    expect(composition, contains('LoggedTransferRecovery(native, requestLog'));
  });

  test('every caller is listed, and those for plugins write entries', () {
    final found = <String>{};
    for (final file in sources()) {
      final text = code(file.readAsStringSync());
      if (!_makes.hasMatch(text)) continue;
      final path = file.path.substring(root.path.length + 1);
      found.add(path);
      if (_others.containsKey(path)) continue;
      expect(
        _forPlugins,
        contains(path),
        reason:
            '$path makes a network request. If it is made for a plugin, write '
            'its entry (PluginRequestLog) and list it here; if not, say why.',
      );
      final requests = RegExp(r'\bSecureHttpRequest\(').allMatches(text);
      expect(
        _forPlugins[path]!.allMatches(text).length,
        greaterThanOrEqualTo(requests.isEmpty ? 1 : requests.length),
        reason: '$path makes a request of a plugin without an entry',
      );
    }
    // The device's player opens a sample by itself: no request to find above.
    expect(
      File(
        '${root.path}/app/lib/features/book_detail/plugin_sample_control.dart',
      ).readAsStringSync(),
      contains('ref.read(streamedSampleLogProvider)('),
    );
    // A list that names files that make no request guards nothing.
    expect(found, {..._forPlugins.keys, ..._others.keys});
  });
}
