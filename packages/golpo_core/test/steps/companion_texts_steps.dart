/// Step definitions for the `companion-texts` domain features. Every step
/// throws until the task named by its scenario's `@wip` tag (TXT-103 to
/// TXT-118) implements it.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart'
    show IoImportFileSystem, createIoZipInflater;
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/drm_fixtures.dart';
import '../support/epub_hostile_corpus.dart';
import '../support/import_test_file_systems.dart';
import 'registry.dart';

Never _pending(String step) => throw UnimplementedError(step);

/// Per-scenario state of the sniffing steps: the file system the file was
/// "picked" from and what the sniffer decided. The linking flow is a later
/// task (TXT-108), so these steps drive the sniffer directly.
final class _SniffWorld {
  final fs = MemoryImportFileSystem();
  var filesBefore = 0;
  TextSniffResult? result;
}

_SniffWorld _sniffWorld(ScenarioContext ctx) =>
    (ctx.state['companion.sniff'] ??= _SniffWorld()) as _SniffWorld;

Future<void> _sniffPath(ScenarioContext ctx, String path) async {
  final w = _sniffWorld(ctx);
  w.filesBefore = w.fs.filesUnder('/').length;
  w.result = await sniffTextFormat(w.fs, path);
}

/// What the TXT decoder made of a fixture. The linking flow is a later task
/// (TXT-108), so the TXT decoding steps drive the decoder directly.
TextDecodeResult? _decoded(ScenarioContext ctx) =>
    ctx.state['companion.decoded'] as TextDecodeResult?;

TextDecoded _decodedText(ScenarioContext ctx) {
  final result = _decoded(ctx);
  expect(result, isA<TextDecoded>(), reason: 'the text was refused: $result');
  return result! as TextDecoded;
}

TextSniffRefused _refused(ScenarioContext ctx) {
  final result = _sniffWorld(ctx).result;
  expect(result, isA<TextSniffRefused>(), reason: 'the file was accepted');
  return result! as TextSniffRefused;
}

/// Per-scenario state of the archive safety steps (TXT-104). The linking
/// flow is a later task (TXT-108), so these steps drive the EPUB archive
/// guard directly on a hostile archive built in the test, over a file
/// system that records every path it changes.
final class _GuardWorld {
  final fs = RecordingImportFileSystem(MemoryImportFileSystem());
  EpubArchiveResult? result;
}

const _guardStaging = '/storage/.golpo-text-staging/link';

_GuardWorld? _guardWorld(ScenarioContext ctx) =>
    ctx.state['companion.guard'] as _GuardWorld?;

Future<void> _guardArchive(ScenarioContext ctx, Uint8List bytes) async {
  final w = _GuardWorld();
  ctx.state['companion.guard'] = w;
  w.fs.inner.addFile('/picked/book.epub', bytes);
  w.result = await EpubArchiveGuard(
    fileSystem: w.fs,
    inflater: createIoZipInflater,
  ).extract(archivePath: '/picked/book.epub', stagingDirectory: _guardStaging);
}

EpubArchiveRefused _guardRefused(ScenarioContext ctx) {
  final result = _guardWorld(ctx)?.result;
  expect(result, isA<EpubArchiveRefused>(), reason: 'the EPUB was accepted');
  return result! as EpubArchiveRefused;
}

/// Per-scenario state of the DRM steps (TXT-106). The linking flow is a
/// later task (TXT-108), so these steps drive the DRM check directly: an
/// EPUB goes through the archive guard on a temporary directory first (the
/// in-memory file system keeps no written bytes), a MOBI is checked in
/// memory.
final class _DrmWorld {
  DrmCheckResult? result;
  List<String> stagedNames = const [];
}

_DrmWorld? _drmWorld(ScenarioContext ctx) =>
    ctx.state['companion.drm'] as _DrmWorld?;

DrmRejected _drmRejected(ScenarioContext ctx) {
  final result = _drmWorld(ctx)?.result;
  expect(result, isA<DrmRejected>(), reason: 'the book was accepted');
  return result! as DrmRejected;
}

Future<void> _drmEpub(ScenarioContext ctx, String encryptionXml) async {
  final w = _DrmWorld();
  ctx.state['companion.drm'] = w;
  final dir = Directory.systemTemp.createTempSync('golpo_drm_step');
  try {
    File('${dir.path}/book.epub')
        .writeAsBytesSync(epubWithEncryptionXml(encryptionXml));
    const fs = IoImportFileSystem();
    final staged =
        await const EpubArchiveGuard(
          fileSystem: fs,
          inflater: createIoZipInflater,
        ).extract(
          archivePath: '${dir.path}/book.epub',
          stagingDirectory: '${dir.path}/staging',
        );
    expect(staged, isA<EpubArchiveStaged>(), reason: 'guard refused: $staged');
    final files = (staged as EpubArchiveStaged).files;
    w.stagedNames = [for (final f in files) f.name];
    w.result = await checkStagedEpubDrm(fs, staged);
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// Registers the steps of `features/companion-texts` tagged `@domain`.
void registerCompanionTextsSteps(StepRegistry registry) {
  registry
    ..define(
      'a backup of the book {string} linked to a text whose source was a local file',
      (ctx, args) => _pending(
        'a backup of the book {string} linked to a text whose source was a local file',
      ),
    )
    ..define(
      'a backup of the book {string} linked to the text {string} of the plugin {string} with manual chapter corrections',
      (ctx, args) => _pending(
        'a backup of the book {string} linked to the text {string} of the plugin {string} with manual chapter corrections',
      ),
    )
    ..define(
      'a file whose hash matches is accepted',
      (ctx, args) => _pending('a file whose hash matches is accepted'),
    )
    ..define(
      'a file with a different hash asks for confirmation',
      (ctx, args) =>
          _pending('a file with a different hash asks for confirmation'),
    )
    ..define(
      'a library with {int} linked texts',
      (ctx, args) => _pending('a library with {int} linked texts'),
    )
    ..define(
      'an unlinked text {string} is stored on the device',
      (ctx, args) =>
          _pending('an unlinked text {string} is stored on the device'),
    )
    ..define(
      'connectivity is lost during the transfer',
      (ctx, args) => _pending('connectivity is lost during the transfer'),
    )
    ..define(
      'each remaining result shows its {string} size when known',
      (ctx, args) =>
          _pending('each remaining result shows its {string} size when known'),
    )
    ..define(
      'it shows an audio line of {int} MB and a {string} line of {int} MB separately',
      (ctx, args) => _pending(
        'it shows an audio line of {int} MB and a {string} line of {int} MB separately',
      ),
    )
    ..define(
      'linking is refused with the amount needed',
      (ctx, args) => _pending('linking is refused with the amount needed'),
    )
    ..define(
      'no download or copy was started',
      (ctx, args) => _pending('no download or copy was started'),
    )
    ..define('nothing is stored', (ctx, args) {
      final w = _sniffWorld(ctx);
      expect(
        w.result,
        isNotNull,
        reason: 'no file was linked in this scenario',
      );
      expect(w.fs.filesUnder('/').length, w.filesBefore);
      expect(w.fs.writeCalls, 0);
    })
    ..define('nothing is written outside the staging area', (ctx, args) async {
      final w = _guardWorld(ctx);
      expect(w?.result, isNotNull, reason: 'no EPUB was read in this scenario');
      for (final path in w!.fs.changedPaths) {
        expect(
          path == _guardStaging || path.startsWith('$_guardStaging/'),
          isTrue,
          reason: 'changed $path outside staging',
        );
      }
      if (w.result is EpubArchiveRefused) {
        expect(await w.fs.list(_guardStaging), isEmpty);
      }
    })
    ..define(
      'only results offering {string} remain',
      (ctx, args) => _pending('only results offering {string} remain'),
    )
    ..define(
      'parsing is refused for that file without expanding the entities',
      (ctx, args) => _pending(
        'parsing is refused for that file without expanding the entities',
      ),
    )
    ..define('reading stops at the limit', (ctx, args) async {
      final refused = _guardRefused(ctx);
      expect(refused.reason, TextRefusal.archiveLimits);
      expect(
        refused.bytesWritten,
        lessThanOrEqualTo(CompanionTextLimits.maxArchiveExpansionBytes),
      );
      expect(await _guardWorld(ctx)!.fs.list(_guardStaging), isEmpty);
    })
    ..define(
      'the Link a text search for {string} is answered by both plugins',
      (ctx, args) => _pending(
        'the Link a text search for {string} is answered by both plugins',
      ),
    )
    ..define(
      'the Link a text search for {string} is answered with results in the formats {string} and {string}',
      (ctx, args) => _pending(
        'the Link a text search for {string} is answered with results in the formats {string} and {string}',
      ),
    )
    ..define(
      'the backup contains no text file bytes',
      (ctx, args) => _pending('the backup contains no text file bytes'),
    )
    ..define(
      'the backup is restored',
      (ctx, args) => _pending('the backup is restored'),
    )
    ..define(
      'the backup lists {int} links',
      (ctx, args) => _pending('the backup lists {int} links'),
    )
    ..define(
      'the book {string} has exactly {int} linked text',
      (ctx, args) =>
          _pending('the book {string} has exactly {int} linked text'),
    )
    ..define(
      'the book {string} has no companion text',
      (ctx, args) => _pending('the book {string} has no companion text'),
    )
    ..define(
      'the book {string} has no linked text',
      (ctx, args) => _pending('the book {string} has no linked text'),
    )
    ..define(
      'the book {string} is deleted',
      (ctx, args) => _pending('the book {string} is deleted'),
    )
    ..define(
      'the chapter matches of {string} are recomputed',
      (ctx, args) => _pending('the chapter matches of {string} are recomputed'),
    )
    ..define(
      'the chapter matches of {string} are unchanged',
      (ctx, args) => _pending('the chapter matches of {string} are unchanged'),
    )
    ..define(
      'the companion card state of {string} is {string}',
      (ctx, args) =>
          _pending('the companion card state of {string} is {string}'),
    )
    ..define(
      'the companion card state of {string} is {string} with the action {string}',
      (ctx, args) => _pending(
        'the companion card state of {string} is {string} with the action {string}',
      ),
    )
    ..define(
      'the decoded text contains the curly quotes {string}',
      (ctx, args) =>
          expect(_decodedText(ctx).text, contains(args[0]! as String)),
    )
    ..define(
      'the decoded text contains {string}',
      (ctx, args) =>
          expect(_decodedText(ctx).text, contains(args[0]! as String)),
    )
    ..define(
      'the decoded text does not start with a byte-order mark',
      (ctx, args) =>
          expect(_decodedText(ctx).text.startsWith('\uFEFF'), isFalse),
    )
    ..define(
      'the downloaded file is discarded',
      (ctx, args) => _pending('the downloaded file is discarded'),
    )
    ..define(
      'the enabled texts plugin {string} offers the EPUB {string} of {int} bytes',
      (ctx, args) => _pending(
        'the enabled texts plugin {string} offers the EPUB {string} of {int} bytes',
      ),
    )
    ..define(
      'the enabled texts plugin {string} offers the EPUB {string} with a wrong SHA-{int}',
      (ctx, args) => _pending(
        'the enabled texts plugin {string} offers the EPUB {string} with a wrong SHA-{int}',
      ),
    )
    ..define(
      'the enabled texts plugins {string} and {string} in that order',
      (ctx, args) => _pending(
        'the enabled texts plugins {string} and {string} in that order',
      ),
    )
    ..define(
      'the file is treated as {string}',
      (ctx, args) => _pending('the file is treated as {string}'),
    )
    ..define(
      'the file, the converted cache, the matches and the reading position are removed',
      (ctx, args) => _pending(
        'the file, the converted cache, the matches and the reading position are removed',
      ),
    )
    ..define(
      'the free space is {int} MB',
      (ctx, args) => _pending('the free space is {int} MB'),
    )
    ..define(
      'the host downloads and validates the file',
      (ctx, args) => _pending('the host downloads and validates the file'),
    )
    ..define(
      'the library contains the book {string} linked to a text',
      (ctx, args) =>
          _pending('the library contains the book {string} linked to a text'),
    )
    ..define(
      'the library contains the book {string} linked to a text of {int} MB',
      (ctx, args) => _pending(
        'the library contains the book {string} linked to a text of {int} MB',
      ),
    )
    ..define(
      'the library contains the book {string} linked to a text with chapter matches',
      (ctx, args) => _pending(
        'the library contains the book {string} linked to a text with chapter matches',
      ),
    )
    ..define(
      'the library contains the book {string} with edited metadata and {int} chapters',
      (ctx, args) => _pending(
        'the library contains the book {string} with edited metadata and {int} chapters',
      ),
    )
    ..define(
      'the library holds the book {string} with {int} MB of audio and a linked text of {int} MB',
      (ctx, args) => _pending(
        'the library holds the book {string} with {int} MB of audio and a linked text of {int} MB',
      ),
    )
    ..define(
      'the new text is the link of {string}',
      (ctx, args) => _pending('the new text is the link of {string}'),
    )
    ..define('the obfuscated fonts are ignored', (ctx, args) {
      final w = _drmWorld(ctx);
      expect(w?.result, isA<DrmClear>(), reason: 'the book was refused');
      // The guard never stages fonts, so none is read or kept.
      expect(
        w!.stagedNames.where(
          (n) => obfuscatableFontExtensions.contains(
            n.split('.').last.toLowerCase(),
          ),
        ),
        isEmpty,
      );
    })
    ..define(
      'the old text appears under unlinked texts',
      (ctx, args) => _pending('the old text appears under unlinked texts'),
    )
    ..define(
      'the playback position of {string} is {int} seconds',
      (ctx, args) =>
          _pending('the playback position of {string} is {int} seconds'),
    )
    ..define(
      'the plugin {string} is installed on a new device',
      (ctx, args) =>
          _pending('the plugin {string} is installed on a new device'),
    )
    ..define(
      'the plugin {string} is removed during the transfer',
      (ctx, args) =>
          _pending('the plugin {string} is removed during the transfer'),
    )
    ..define(
      'the previous link of {string} is unchanged',
      (ctx, args) => _pending('the previous link of {string} is unchanged'),
    )
    ..define(
      'the results are in {int} sections named {string} and {string} in plugin management order',
      (ctx, args) => _pending(
        'the results are in {int} sections named {string} and {string} in plugin management order',
      ),
    )
    ..define(
      'the search state has the section {string} with results badged {string}',
      (ctx, args) => _pending(
        'the search state has the section {string} with results badged {string}',
      ),
    )
    ..define(
      'the section {string} comes after the section of {string}',
      (ctx, args) =>
          _pending('the section {string} comes after the section of {string}'),
    )
    ..define(
      'the storage usage of companion texts drops by {int} MB',
      (ctx, args) =>
          _pending('the storage usage of companion texts drops by {int} MB'),
    )
    ..define(
      'the text file and the derived data are removed',
      (ctx, args) => _pending('the text file and the derived data are removed'),
    )
    ..define(
      'the text is rejected as unsafe',
      (ctx, args) =>
          expect(_guardRefused(ctx).message, TextRefusal.unsafe.message),
    )
    ..define(
      'the text is rejected with a message naming the formats {string}',
      (ctx, args) =>
          expect(_refused(ctx).message, contains(args[0]! as String)),
    )
    ..define('the text is rejected with {string}', (ctx, args) {
      final decoded = _decoded(ctx);
      expect(
        _drmWorld(ctx) != null
            ? _drmRejected(ctx).message
            : _guardWorld(ctx) != null
            ? _guardRefused(ctx).message
            : decoded is TextDecodeRefused
            ? decoded.message
            : _refused(ctx).message,
        args[0]! as String,
      );
    })
    ..define(
      'the text is restored with the saved corrections',
      (ctx, args) =>
          _pending('the text is restored with the saved corrections'),
    )
    ..define(
      'the text {string} of {string} is downloading for {string}',
      (ctx, args) =>
          _pending('the text {string} of {string} is downloading for {string}'),
    )
    ..define(
      'the title, author, cover, chapters and position of {string} are exactly as before',
      (ctx, args) => _pending(
        'the title, author, cover, chapters and position of {string} are exactly as before',
      ),
    )
    ..define(
      'the transfer is cancelled and the partial files are deleted',
      (ctx, args) => _pending(
        'the transfer is cancelled and the partial files are deleted',
      ),
    )
    ..define(
      'the transfer resumes and the file is validated before {string} is linked',
      (ctx, args) => _pending(
        'the transfer resumes and the file is validated before {string} is linked',
      ),
    )
    ..define(
      'the user chooses {string}',
      (ctx, args) => _pending('the user chooses {string}'),
    )
    ..define(
      'the user deletes {string} with the option {string} off',
      (ctx, args) =>
          _pending('the user deletes {string} with the option {string} off'),
    )
    ..define(
      'the user deletes {string} with the option {string} on',
      (ctx, args) =>
          _pending('the user deletes {string} with the option {string} on'),
    )
    ..define(
      'the user exports a backup',
      (ctx, args) => _pending('the user exports a backup'),
    )
    ..define(
      'the user links a DRM-protected file over the existing text and confirms the replacement',
      (ctx, args) => _pending(
        'the user links a DRM-protected file over the existing text and confirms the replacement',
      ),
    )
    ..define(
      'the user links a MOBI whose header marks encryption to {string}',
      (ctx, args) async {
        final w = _DrmWorld();
        ctx.state['companion.drm'] = w;
        final fs = MemoryImportFileSystem()
          ..addFile('/picked/book.mobi', mobiFile(encryption: 1));
        w.result = await checkMobiDrm(fs, '/picked/book.mobi');
      },
    )
    ..define(
      'the user links a binary file with no recognised signature to {string}',
      (ctx, args) async {
        final bytes = File(
          '${findRepoRoot().path}/packages/golpo_core/test/fixtures/companion/'
          'binary-named.txt',
        ).readAsBytesSync();
        _sniffWorld(ctx).fs
            .addFile('/picked/data.bin', Uint8List.fromList(bytes));
        await _sniffPath(ctx, '/picked/data.bin');
      },
    )
    ..define('the user links a file of {int} MB to {string}', (
      ctx,
      args,
    ) async {
      _sniffWorld(ctx).fs.addGeneratedFile(
        '/picked/big.epub',
        (args[0]! as int) * 1024 * 1024,
      );
      await _sniffPath(ctx, '/picked/big.epub');
    })
    ..define(
      'the user links a new valid text over the existing one and confirms the replacement',
      (ctx, args) => _pending(
        'the user links a new valid text over the existing one and confirms the replacement',
      ),
    )
    ..define(
      'the user links a valid text of {int} MB to {string}',
      (ctx, args) =>
          _pending('the user links a valid text of {int} MB to {string}'),
    )
    ..define(
      'the user links an EPUB that contains an entry named {string} to {string}',
      (ctx, args) => _guardArchive(ctx, epubWithEntryNamed(args[0]! as String)),
    )
    ..define(
      'the user links an EPUB that would expand beyond {int} MB to {string}',
      (ctx, args) =>
          _guardArchive(ctx, epubDeclaringExpansion(args[0]! as int)),
    )
    ..define(
      'the user links an EPUB whose encryption file declares content encryption other than font obfuscation to {string}',
      (ctx, args) => _drmEpub(ctx, adeptXml()),
    )
    ..define(
      'the user links an EPUB whose encryption file lists only font obfuscation to {string}',
      (ctx, args) => _drmEpub(ctx, obfuscationOnlyXml()),
    )
    ..define(
      'the user links an EPUB whose only chapter declares recursive XML entities to {string}',
      (ctx, args) => _pending(
        'the user links an EPUB whose only chapter declares recursive XML entities to {string}',
      ),
    )
    ..define(
      'the user links an EPUB with a compression ratio above {int} to {int} to {string}',
      (ctx, args) async {
        final bytes = epubWithHighRatioEntry();
        expect(
          entryRatio(bytes, 'OEBPS/bomb.xhtml'),
          greaterThan((args[0]! as int) / (args[1]! as int)),
        );
        await _guardArchive(ctx, bytes);
      },
    )
    ..define(
      'the user links an EPUB with no readable chapters to {string}',
      (ctx, args) => _pending(
        'the user links an EPUB with no readable chapters to {string}',
      ),
    )
    ..define('the user links the TXT fixture {string} to {string}', (
      ctx,
      args,
    ) async {
      final name = args[0]! as String;
      final bytes = File(
        '${findRepoRoot().path}/packages/golpo_core/test/fixtures/companion/'
        '$name',
      ).readAsBytesSync();
      final fs = MemoryImportFileSystem()..addFile('/in/$name', bytes);
      ctx.state['companion.decoded'] = await decodeTextFile(fs, '/in/$name');
    })
    ..define(
      'the user links the fixture {string} renamed to {string} to {string}',
      (ctx, args) => _pending(
        'the user links the fixture {string} renamed to {string} to {string}',
      ),
    )
    ..define(
      'the user links the text {string} of {string} to {string}',
      (ctx, args) =>
          _pending('the user links the text {string} of {string} to {string}'),
    )
    ..define(
      'the user links the unlinked text {string} to {string} from the Link a text screen',
      (ctx, args) => _pending(
        'the user links the unlinked text {string} to {string} from the Link a text screen',
      ),
    )
    ..define(
      'the user links the valid EPUB fixture {string} to {string}',
      (ctx, args) => _pending(
        'the user links the valid EPUB fixture {string} to {string}',
      ),
    )
    ..define(
      'the user opens the storage view of {string}',
      (ctx, args) => _pending('the user opens the storage view of {string}'),
    )
    ..define(
      'the user selects the format filter {string}',
      (ctx, args) => _pending('the user selects the format filter {string}'),
    )
    ..define(
      'the user unlinks the text of {string} and deletes the file',
      (ctx, args) => _pending(
        'the user unlinks the text of {string} and deletes the file',
      ),
    )
    ..define(
      'the user unlinks the text of {string} and keeps the file',
      (ctx, args) =>
          _pending('the user unlinks the text of {string} and keeps the file'),
    );
}
