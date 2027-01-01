/// A small made-up speech data pack, a server on loopback that hands it out
/// the way Hugging Face does (a redirect to another host) and the app's real
/// download engine, led to that server whatever host it asks for. Nothing
/// here can reach the network.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_catalog.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_state.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_transfer_policy.dart';
import 'package:golpo/platform/connectivity/platform_connectivity.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:path/path.dart' as p;

import 'range_file_server.dart';

/// Where the pretended Hugging Face sends on to.
const speechDataFileHost = 'files.cdn.example.net';

/// The network of a test, [kind] settable.
final class FakeSpeechNetwork implements AppConnectivity {
  FakeSpeechNetwork([this._kind = NetworkKind.wifi]);

  NetworkKind _kind;
  final _kinds = StreamController<NetworkKind>.broadcast(sync: true);

  @override
  NetworkKind get kind => _kind;
  set kind(NetworkKind value) {
    _kind = value;
    _kinds.add(value);
  }

  @override
  Stream<NetworkKind> get kindChanges => _kinds.stream;
  @override
  bool get isOnline => _kind != NetworkKind.offline;
  @override
  Stream<bool> get changes =>
      _kinds.stream.map((kind) => kind != NetworkKind.offline);
}

/// A clock whose timers fire at once, so that no test waits between tries.
final class _ImpatientClock implements Clock {
  const _ImpatientClock();

  @override
  DateTime now() => DateTime.now();
  @override
  Timer schedule(Duration delay, void Function() callback) =>
      Timer(Duration.zero, callback);
  @override
  Timer scheduleRepeating(Duration period, void Function() callback) =>
      throw UnsupportedError('no repeating timers');
}

/// The rules every address is put to, without the name lookup, which a test
/// cannot do. Connects to the test's server.
final class _RulesWithoutLookup implements TransferConnectionPolicy {
  _RulesWithoutLookup(this._rig);

  final SpeechDataRig _rig;

  @override
  Future<ConnectionDecision> check(
    TransferRequest request,
    Uri target, {
    required int hop,
  }) async {
    final refusal = SecureTransferPolicy.urlRefusal(request, target);
    if (refusal != null) return ConnectionRefused(refusal);
    if (_rig.unsafe) return const ConnectionRefused('a private address');
    _rig.asked.add(target);
    return const ConnectionAllowed();
  }
}

/// The disk, which is full after [left] more bytes.
final class FillingPartFiles implements PartFileSystem {
  int? left;
  static const _disk = IoPartFileSystem();

  @override
  Future<PartFileHandle> open(String path) async =>
      _FillingFile(this, await _disk.open(path));
  @override
  Future<void> delete(String path) => _disk.delete(path);
}

final class _FillingFile implements PartFileHandle {
  _FillingFile(this._files, this._file);

  final FillingPartFiles _files;
  final PartFileHandle _file;

  @override
  Future<void> append(List<int> bytes) {
    if (_files.left case final left?) {
      if (bytes.length > left) {
        throw const FileSystemException('write', '', OSError('full', 28));
      }
      _files.left = left - bytes.length;
    }
    return _file.append(bytes);
  }

  @override
  Future<int> length() => _file.length();
  @override
  Future<void> truncate(int length) => _file.truncate(length);
  @override
  Future<void> close() => _file.close();
}

/// Made-up bytes, packed (`fixtures/`), with their SHA-256 packed and
/// unpacked.
const _fixtures = {
  'words': (
    'ec53d495130ace378107b9d7fdbf4eca85e5bfbda5abdca7d306baab7ff15cd9',
    '8f3dac6e9e6ed6b8dbdcfae718dfd1fc2e3ed30892e22b43bab7f8db5fd994b8',
  ),
  'voice': (
    'f82dc69f8fe951f0ad36cd3d99ecacec9a87baebaa2cc4fbbaa593a481e939cf',
    'ab34fdbbe8891f38170690f435756e80a9a52d3ae4b6e33f3dc866b5e4427fe3',
  ),
};

Uint8List _packed(String name) =>
    File('test/features/companion_text/speech_data/fixtures/$name.gz')
        .readAsBytesSync();

/// See the library comment. Everything is removed at the end of the test.
final class SpeechDataRig {
  SpeechDataRig._(this._server, this.root) {
    _server.listen(_answer);
  }

  static Future<SpeechDataRig> start() async {
    // The widget binding answers every HttpClient with a 400.
    HttpOverrides.global = null;
    final rig = SpeechDataRig._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      await Directory.systemTemp.createTemp('golpo-speech-'),
    );
    rig.serve();
    return rig;
  }

  final HttpServer _server;

  /// The app's storage directory.
  final Directory root;

  final network = FakeSpeechNetwork();
  final settings = DownloadNetworkSettings.defaults();
  final disk = FillingPartFiles();
  int? freeBytes;

  /// The network answers every name with a private address, as a sign-in page
  /// or a filter does.
  bool unsafe = false;

  /// The unpacked files.
  final words = Uint8List.fromList(gzip.decode(_packed('words')));
  final voice = Uint8List.fromList(gzip.decode(_packed('voice')));

  /// What the server hands out; by name, packed.
  final files = RangeFiles();

  /// Every address that was asked for, and the headers of each request.
  final List<Uri> asked = [];
  final List<Map<String, String>> headers = [];

  /// Where the first host sends on to, in place of the file server.
  String? redirectTo;

  ServedFile get servedWords => files.files[wordsName]!;
  static const wordsName = 'words.gz';
  static const voiceName = 'voice.gz';

  late final SpeechDataPack pack = packWith();

  /// The pack, or one that expects [wordsBytes] bytes or another check sum
  /// ([wordsSha256]) after unpacking.
  SpeechDataPack packWith({int? wordsBytes, String? wordsSha256}) {
    SpeechDataFile file(String name, int bytes, [String? sha256]) {
      final (packedSha256, unpackedSha256) = _fixtures[name]!;
      return SpeechDataFile(
        name: name,
        url: 'https://$speechDataHost/$name.gz',
        packedBytes: _packed(name).length,
        packedSha256: packedSha256,
        bytes: bytes,
        sha256: sha256 ?? unpackedSha256,
      );
    }

    return SpeechDataPack(
      language: 'en',
      codes: const {'en'},
      version: '1',
      recogniser: file('words', wordsBytes ?? words.length, wordsSha256),
      voiceDetector: file('voice', voice.length),
    );
  }

  /// Puts the right files on the server.
  void serve() {
    files.files[wordsName] = ServedFile(_packed('words'));
    files.files[voiceName] = ServedFile(_packed('voice'));
  }

  Future<void> _answer(HttpRequest request) async {
    final sent = <String, String>{};
    request.headers.forEach((name, values) => sent[name] = values.join(', '));
    headers.add(sent);
    if (request.headers.host == speechDataHost) {
      request.response
        ..statusCode = HttpStatus.found
        ..headers.set('set-cookie', 'who=you; Path=/')
        ..headers.set(
          'location',
          redirectTo ??
              'https://$speechDataFileHost${request.uri.path}?signed=1',
        );
      return request.response.close();
    }
    return files.handle(request);
  }

  HttpRangeEngine engine() => HttpRangeEngine(
    policy: SpeechDataTransferPolicy(_RulesWithoutLookup(this)),
    clock: const _ImpatientClock(),
    files: disk,
    progressBytes: 16 * 1024,
    // Without a name, as the client of the real policy.
    client: HttpClient()
      ..userAgent = null
      ..connectionFactory = (uri, proxyHost, proxyPort) =>
          Socket.startConnect(InternetAddress.loopbackIPv4, _server.port),
  );

  /// The speech data, opened, as after a start of the app.
  Future<SpeechData> open([
    SpeechDataPack? other,
    FileVerifier verifier = const IsolateFileVerifier(),
  ]) async {
    final moving = engine();
    final data = SpeechData(
      pack: other ?? pack,
      storageRoot: root.path,
      engine: moving,
      connectivity: network,
      settings: settings,
      freeBytes: () async => freeBytes,
      verifier: verifier,
    );
    _open.add(() async {
      await data.dispose();
      await moving.close();
    });
    await data.open();
    return data;
  }

  final List<Future<void> Function()> _open = [];

  /// The names of all files below the speech data directory.
  Set<String> get onDisk {
    final directory = Directory(p.join(root.path, speechDataDirectoryName));
    if (!directory.existsSync()) return {};
    return {
      for (final entry in directory.listSync(recursive: true))
        if (entry is File) p.relative(entry.path, from: directory.path),
    };
  }

  File file(String path) =>
      File(p.join(root.path, speechDataDirectoryName, path));

  Future<void> close() async {
    for (final close in _open) {
      await close();
    }
    files.releaseAll();
    await _server.close(force: true);
    await root.delete(recursive: true);
  }
}

/// Waits for a state of type [T].
Future<T> speechDataComesTo<T extends SpeechDataState>(SpeechData data) async =>
    (await data.states
            .firstWhere((state) => state is T)
            .timeout(const Duration(seconds: 10)))
        as T;

/// Waits for the end of a download: ready or failed.
Future<SpeechDataState> speechDataEnds(SpeechData data) => data.states
    .firstWhere(
      (state) => state is SpeechDataReady || state is SpeechDataFailed,
    )
    .timeout(const Duration(seconds: 10));

/// [start]s a rig and removes it after the test.
Future<SpeechDataRig> speechDataRig() async {
  final rig = await SpeechDataRig.start();
  addTearDown(rig.close);
  return rig;
}
