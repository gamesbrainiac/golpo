// A text is never encrypted (add-companion-texts task 5.4; design D15;
// plugin-host-api spec, "Text download descriptor contract"): the download
// manager refuses a `text` descriptor that carries key material by itself,
// however it was built, at the enqueue and at a refresh.
//
// The whole path, from a plugin's own answer to this queue, is walked in
// `packages/golpo_plugin_host/test/security/text_content_key_path_test.dart`.
@Tags(['security'])
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';

DownloadDescriptor _text({ContentKey? key, List<int>? fileIv}) =>
    DownloadDescriptor(
      files: [
        DownloadFile(
          url: Uri.https(rigFileHost, '/dracula.epub'),
          sizeBytes: 1000,
          mimeType: 'application/epub+zip',
          iv: fileIv,
        ),
      ],
      contentKey: key,
    );

ContentKey _key(ContentKeyScheme scheme, {bool perFile = false}) => ContentKey(
  scheme: scheme,
  key: List.filled(scheme.keyLength, 7),
  iv: perFile ? null : List.filled(scheme.ivLength, 1),
  perFile: perFile,
);

void main() {
  // Each is well formed: an audiobook may carry it.
  final encrypted = <String, DownloadDescriptor>{
    for (final s in ContentKeyScheme.values) ...{
      'a ${s.wireName} key': _text(key: _key(s)),
      'a ${s.wireName} key per file': _text(
        key: _key(s, perFile: true),
        fileIv: List.filled(s.ivLength, 1),
      ),
    },
  };

  for (final MapEntry(key: what, value: descriptor) in encrypted.entries) {
    test('a text with $what is refused and stores nothing', () async {
      expect(checkDownloadDescriptor(descriptor), isNull);
      final rig = DownloadManagerRig();
      addTearDown(rig.close);

      final outcome = await rig.enqueue(
        'Dracula',
        kind: DownloadKind.text,
        descriptor: descriptor,
      );

      expect(outcome, isA<EnqueueRejected>());
      expect(
        (outcome as EnqueueRejected).violation,
        DownloadLimitViolation.textContentKey,
      );
      expect(await rig.store.queue(), isEmpty);
      expect(rig.engine.started, isEmpty);
    });
  }

  test('a text file with an IV and no key is refused', () {
    expect(
      checkDownloadDescriptor(
        _text(fileIv: List.filled(16, 1)),
        kind: DownloadKind.text,
      ),
      DownloadLimitViolation.textContentKey,
    );
  });

  test('a plain text is queued', () async {
    final rig = DownloadManagerRig();
    addTearDown(rig.close);
    final outcome = await rig.enqueue(
      'Dracula',
      kind: DownloadKind.text,
      descriptor: _text(),
    );
    expect(outcome, isA<EnqueueAccepted>());
    expect(rig.engine.started, hasLength(1));
  });
}
