// Fakes for the update check (add-open-distribution task 2.8): a releases
// transport that records every request and answers from a script, a clock
// that only moves when told to, and the API fixtures.
//
// The fixtures in test/features/updates/fixtures/ follow the documented
// shape of GitHub's `GET /repos/{owner}/{repo}/releases/latest` answer;
// they were written by hand (no test or agent calls the real API).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo/features/updates/releases_transport.dart';
import 'package:golpo/features/updates/update_checker.dart';

import 'replace_unlink_harness.dart' show MemorySettingsStore;

export 'replace_unlink_harness.dart' show MemorySettingsStore;

/// The repository the tests check.
const testReleasesRepo = 'gamesbrainiac/golpo-releases';

/// The bytes of fixture [name] (under test/features/updates/fixtures/).
Uint8List releaseFixture(String name) =>
    File('test/features/updates/fixtures/$name').readAsBytesSync();

/// A 200 answer with [body] and, when given, an `ETag`.
ReleasesAnswer ok(Uint8List body, {String? etag}) =>
    ReleasesAnswer(200, {'etag': ?etag}, body);

/// A 200 answer whose body is [json] encoded.
ReleasesAnswer okJson(Object? json) =>
    ok(Uint8List.fromList(utf8.encode(jsonEncode(json))));

/// An answer with [status], [headers] and no body.
ReleasesAnswer status(int status, [Map<String, String> headers = const {}]) =>
    ReleasesAnswer(status, headers, Uint8List(0));

/// A [ReleasesTransport] answering from [script] in order (a
/// [ReleasesAnswer] or a [ReleasesTransportFailure]); records every request.
final class FakeReleasesTransport implements ReleasesTransport {
  FakeReleasesTransport([Iterable<Object> script = const []])
    : _script = [...script];

  final List<Object> _script;

  /// Every request sent, in order.
  final requests = <ReleasesRequest>[];

  /// Adds answers to the end of the script.
  void then(Object step) => _script.add(step);

  @override
  Future<ReleasesAnswer> get(ReleasesRequest request) async {
    requests.add(request);
    if (_script.isEmpty) throw StateError('no scripted answer left');
    final step = _script.removeAt(0);
    if (step is ReleasesTransportFailure) {
      throw ReleasesTransportException(step);
    }
    return step as ReleasesAnswer;
  }
}

/// A clock that moves only through [advance] or [now].
final class FakeClock {
  FakeClock([DateTime? start]) : now = start ?? DateTime.utc(2026, 12, 25, 8);

  DateTime now;

  void advance(Duration by) => now = now.add(by);

  DateTime call() => now;
}

/// A checker on [transport], [settings] and [clock] for an app at
/// [installed]. A new checker on the same [settings] is an app restart.
UpdateChecker testChecker({
  required FakeReleasesTransport transport,
  required MemorySettingsStore settings,
  required FakeClock clock,
  String installed = '1.4.0',
}) => UpdateChecker(
  releasesRepo: testReleasesRepo,
  transport: transport,
  settings: settings,
  installedVersion: installed,
  clock: clock.call,
);

/// The state the update-check BDD steps share within one scenario.
final class UpdateCheckWorld {
  final transport = FakeReleasesTransport();
  final settings = MemorySettingsStore();
  final clock = FakeClock();

  /// One app start: a new checker on the stored settings, whose start-up
  /// check is automatic (throttled).
  Future<void> start() => testChecker(
    transport: transport,
    settings: settings,
    clock: clock,
  ).check();
}

/// The current scenario's world; steps that start one replace it.
UpdateCheckWorld updateCheckWorld = UpdateCheckWorld();
