// What `host.crypto.sha256` costs the isolate that draws the picture (task
// 2.22 of add-plugin-runtime). All isolates of the app share one heap, so
// every collection a plugin's worker provokes stops the UI isolate too.
//
//   fvm dart build cli -t benchmark/hash_ui_cost.dart -o <folder>
//   DART_VM_OPTIONS=--verbose_gc <folder>/bundle/bin/hash_ui_cost <mode> <hashes>
//
// Modes: `text` (60,000 characters, 60 hashes in flight, the plugin of the
// journey `plugin-isolation`), `bytes` (48 KiB as base64, one after the
// other: how a plugin hashes a file). `idle` makes no hash. The lines
// between "BEGIN" and "END" are the collections of the hashing.
library;

import 'dart:async';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

const _source = '''
async function search(mode, count) {
  if (mode === 'text') {
    const big = 'h'.repeat(60000);
    let left = count;
    const again = () => left-- > 0 ? host.crypto.sha256(big).then(again) : null;
    await Promise.all(Array.from({ length: 60 }, again));
    return null;
  }
  const chunk = { base64: 'aGFz'.repeat(16384) };
  for (let i = 0; i < count; i++) await host.crypto.sha256(chunk);
  return null;
}
function getDetails(id) { return { id }; }
''';

Future<void> main(List<String> args) async {
  final mode = args[0];
  final count = int.parse(args[1]);
  final dir = Directory.systemTemp.createTempSync('golpo-bench-');
  final file = File('${dir.path}/plugin.js')..writeAsStringSync(_source);
  final rt = PluginRuntime(
    PluginBundle(
      pluginId: 'org.example.bench',
      capabilities: const {PluginCapability.search},
      bundlePath: file.path,
      sha256: hexOf(const DartSha256().hashSync(file.readAsBytesSync()).bytes),
      networkDomains: const [],
    ),
    signInFlavour: SignInFlavour.open,
  );
  await rt.load();
  Future<void> work(int n) => mode == 'idle'
      ? Future<void>.delayed(const Duration(seconds: 3))
      : rt.call('search', [mode, n]);
  await work(200); // warm

  // A stand-in for the frames: how late a 4 ms timer comes.
  final late_ = <int>[];
  final clock = Stopwatch()..start();
  var due = clock.elapsedMicroseconds;
  final timer = Timer.periodic(const Duration(milliseconds: 4), (_) {
    due += 4000;
    late_.add(clock.elapsedMicroseconds - due);
  });
  stderr.writeln('BEGIN');
  final watch = Stopwatch()..start();
  await work(count);
  watch.stop();
  stderr.writeln('END');
  timer.cancel();
  late_.sort();
  final perByte = mode == 'text' ? 60000 : 49152;
  final mb = count * perByte / 1e6;
  stdout.writeln(
    '$mode: ${mb.toStringAsFixed(0)} MB in ${watch.elapsedMilliseconds} ms, '
    '${(mb * 1000 / watch.elapsedMilliseconds).toStringAsFixed(1)} MB/s; '
    'timer late p50 ${late_[late_.length ~/ 2]} us, '
    'p99 ${late_[late_.length * 99 ~/ 100]} us',
  );
  await rt.dispose();
  dir.deleteSync(recursive: true);
}
