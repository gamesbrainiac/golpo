// A document that cannot be read in place is copied once from its stream
// (LIB-228, owner answer Q2); failure and cancel leave nothing behind.
import 'dart:io';

import 'package:test/test.dart';

import '../steps/library_link_import_steps.dart';
import '../steps/registry.dart';

void main() {
  late LinkWorld w;
  late Directory scratch;

  setUp(() async {
    final ctx = ScenarioContext();
    w = LinkWorld.of(ctx);
    scratch = Directory(w.import.diskRoot);
    w.pickCloud('remote.m4b');
  });

  tearDown(() async {
    await w.import.library.dispose();
  });

  List<String> leftovers() => [
    for (final e
        in scratch.existsSync()
            ? scratch.listSync(recursive: true)
            : <FileSystemEntity>[])
      if (e is File) e.path,
  ];

  test(
    'a stream that drops mid-copy fails cleanly and gives back the grant',
    () async {
      w.access.streamFailsAfter = 100;
      final summary = await w.importPicked();
      expect(summary.imported, isEmpty);
      expect(summary.rejected, hasLength(1));
      expect(leftovers().where((p) => p.contains('/Books/')), isEmpty);
      expect(w.access.openStreams, 0);
      expect(await w.grants(), isNot(contains(w.picked.single.grantUri)));
    },
  );

  test('cancel in the middle of the copy removes the partial file', () async {
    w.access.onStreamRead = (uri, served) {
      if (served > 0) w.import.token.cancel();
    };
    final summary = await w.importPicked();
    expect(summary.cancelled, isTrue);
    expect(summary.imported, isEmpty);
    expect(leftovers().where((p) => p.contains('/Books/')), isEmpty);
    expect(w.access.openStreams, 0);
  });
}
