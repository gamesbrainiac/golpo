/// A fake web host for the unpacked-source adapter (task 1.14): serves
/// files by URL through [UnpackedFileFetcher] and records every request.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// Where the default unpacked package lives in tests.
final Uri testManifestUrl = Uri.parse('https://example.org/p/manifest.json');

/// One canned answer. [respond] is called per request, so a body stream is
/// fresh each time.
typedef FakeAnswer = Future<UnpackedFetchResult> Function(Uri url);

/// A web host: URL -> answer; anything else is not found.
class FakeUnpackedHost implements UnpackedFileFetcher {
  FakeUnpackedHost([Map<Uri, FakeAnswer>? answers]) : answers = answers ?? {};

  /// Serves [files] (name -> bytes, `manifest.json` included) beside
  /// [manifestUrl].
  factory FakeUnpackedHost.beside(
    Map<String, List<int>> files, {
    Uri? manifestUrl,
    int chunkSize = 4096,
  }) {
    final base = manifestUrl ?? testManifestUrl;
    final host = FakeUnpackedHost();
    for (final MapEntry(key: name, value: bytes) in files.entries) {
      host.answers[name == 'manifest.json' ? base : base.resolve(name)] =
          serveBytes(bytes, chunkSize: chunkSize);
    }
    return host;
  }

  final Map<Uri, FakeAnswer> answers;

  /// Every URL requested, in order.
  final List<Uri> requested = [];

  @override
  Future<UnpackedFetchResult> fetch(Uri url) {
    requested.add(url);
    final answer = answers[url];
    if (answer == null) return Future.value(const FileNotFound());
    return answer(url);
  }

  /// [url] beside the default manifest.
  Uri beside(String name, {Uri? manifestUrl}) =>
      (manifestUrl ?? testManifestUrl).resolve(name);
}

/// Serves [bytes] in [chunkSize] chunks, optionally declaring a length, from
/// a final URL after redirects.
FakeAnswer serveBytes(
  List<int> bytes, {
  int chunkSize = 4096,
  int? declaredLength,
  Uri? finalUrl,
  int redirects = 0,
}) =>
    (url) async => FetchedFile(
      finalUrl: finalUrl ?? url,
      redirects: redirects,
      declaredLength: declaredLength,
      body: Stream.fromIterable([
        for (var i = 0; i < bytes.length; i += chunkSize)
          Uint8List.fromList(
            bytes.sublist(
              i,
              i + chunkSize > bytes.length ? bytes.length : i + chunkSize,
            ),
          ),
      ]),
    );

/// A body that never ends: [chunk] bytes of filler every time it is asked,
/// counting what was produced into [produced].
FakeAnswer serveEndless({
  int chunk = 64 * 1024,
  int? declaredLength,
  List<int>? produced,
}) =>
    (url) async => FetchedFile(
      finalUrl: url,
      declaredLength: declaredLength,
      body: () async* {
        while (true) {
          produced?.add(chunk);
          yield Uint8List(chunk)..fillRange(0, chunk, 0x20);
        }
      }(),
    );

/// A body that sends [first] and then waits until cancelled, recording the
/// cancellation in [cancelled].
FakeAnswer serveStalled(List<int> first, Completer<void> cancelled) =>
    (url) async {
      late StreamController<List<int>> controller;
      controller = StreamController<List<int>>(
        onListen: () => controller.add(Uint8List.fromList(first)),
        onCancel: () {
          if (!cancelled.isCompleted) cancelled.complete();
          return controller.close();
        },
      );
      return FetchedFile(finalUrl: url, body: controller.stream);
    };

/// A fixed failure.
FakeAnswer serveFailure(UnpackedFetchFailure failure) =>
    (url) async => FetchFailed(failure, detail: 'fake ${failure.name}');

/// A body that sends [first] and then breaks off with an error.
FakeAnswer serveBrokenBody(List<int> first) =>
    (url) async => FetchedFile(
      finalUrl: url,
      body: () async* {
        yield Uint8List.fromList(first);
        throw const SocketException('connection reset');
      }(),
    );
