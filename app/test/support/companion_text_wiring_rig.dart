/// The app's real companion text wiring for the wiring tests (task 1.28 of
/// add-companion-texts): the app's own providers on a real library database
/// file and real folders in a temp directory, the production isolate worker
/// and converters, a fake picker and a free-space figure the test sets.
///
/// [CompanionWiringRig.launch] builds a provider scope like the app's;
/// [relaunch] throws it away and builds a new one over the same folders (a
/// killed and restarted app).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' show addTearDown;
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/features/companion_text/unlinked/unlinked_texts_port.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/delete_book.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo/platform/text_picker/fake_text_file_picker.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import 'external_link_launcher_override.dart';
import 'fake_connectivity_source.dart' show quietConnectivityOverride;

/// The title of [wiringEpub].
const wiringEpubTitle = 'Wiring Test Book';

/// A stored-only zip of [entries] in order (the first one is `mimetype`).
Uint8List storedZip(List<(String, List<int>)> entries) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  void u16(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
  void u32(BytesBuilder b, int v) =>
      b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  for (final (name, data) in entries) {
    final nameBytes = utf8.encode(name);
    final crc = zipCrc32Update(0, data);
    final offset = out.length;
    u32(out, 0x04034b50);
    u16(out, 20);
    u16(out, 0); // flags
    u16(out, 0); // stored
    u16(out, 0); // time
    u16(out, 0x21); // date: 1980-01-01
    u32(out, crc);
    u32(out, data.length);
    u32(out, data.length);
    u16(out, nameBytes.length);
    u16(out, 0);
    out
      ..add(nameBytes)
      ..add(data);
    u32(central, 0x02014b50);
    u16(central, 20);
    u16(central, 20);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0x21);
    u32(central, crc);
    u32(central, data.length);
    u32(central, data.length);
    u16(central, nameBytes.length);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u32(central, 0);
    u32(central, offset);
    central.add(nameBytes);
  }
  final centralOffset = out.length;
  final centralBytes = central.takeBytes();
  out.add(centralBytes);
  u32(out, 0x06054b50);
  u16(out, 0);
  u16(out, 0);
  u16(out, entries.length);
  u16(out, entries.length);
  u32(out, centralBytes.length);
  u32(out, centralOffset);
  u16(out, 0);
  return out.takeBytes();
}

const _container = '''
<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>
''';

const _opf =
    '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="id">golpo-wiring-test</dc:identifier>
    <dc:title>$wiringEpubTitle</dc:title>
    <dc:creator>Golpo Tests</dc:creator>
    <dc:language>en</dc:language>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="c1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>
    <item id="c2" href="chapter2.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine><itemref idref="c1"/><itemref idref="c2"/></spine>
</package>
''';

const _nav = '''
<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>Contents</title></head>
<body><nav epub:type="toc"><ol>
<li><a href="chapter1.xhtml">Chapter One</a></li>
<li><a href="chapter2.xhtml">Chapter Two</a></li>
</ol></nav></body>
</html>
''';

String _chapter(String title) =>
    '''
<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
<head><title>$title</title></head>
<body><h1>$title</h1>
${List.filled(40, '<p>A paragraph written for the Golpo wiring tests.</p>').join('\n')}
</body>
</html>
''';

/// A valid EPUB 3 with two chapters, generated here (no binary fixture).
Uint8List wiringEpub({List<(String, List<int>)> extra = const []}) =>
    storedZip([
      ('mimetype', ascii.encode('application/epub+zip')),
      ('META-INF/container.xml', utf8.encode(_container)),
      ...extra,
      ('OEBPS/content.opf', utf8.encode(_opf)),
      ('OEBPS/nav.xhtml', utf8.encode(_nav)),
      ('OEBPS/chapter1.xhtml', utf8.encode(_chapter('Chapter One'))),
      ('OEBPS/chapter2.xhtml', utf8.encode(_chapter('Chapter Two'))),
    ]);

/// [wiringEpub] with an Adobe ADEPT style `encryption.xml` (DRM).
Uint8List drmEpub() => wiringEpub(
  extra: [
    (
      'META-INF/encryption.xml',
      utf8.encode(
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" '
        'xmlns:enc="http://www.w3.org/2001/04/xmlenc#">'
        '<enc:EncryptedData><enc:EncryptionMethod '
        'Algorithm="http://www.w3.org/2001/04/xmlenc#aes128-cbc"/>'
        '<enc:CipherData><enc:CipherReference URI="OEBPS/chapter1.xhtml"/>'
        '</enc:CipherData></enc:EncryptedData></encryption>',
      ),
    ),
  ],
);

/// Says yes (or [answer]) to every confirmation and records them.
final class RecordingConfirmations implements CompanionTextConfirmations {
  bool answer = true;
  final asked = <String>[];

  @override
  Future<bool> replace(CompanionTextLink current, PickedTextFile next) async {
    asked.add('replace ${current.title} with ${next.name}');
    return answer;
  }

  @override
  Future<bool> differentFile(CompanionTextLink current) async {
    asked.add('different ${current.title}');
    return answer;
  }
}

/// The player is never loaded in these tests.
final class _IdleLauncher implements BookLauncher {
  const _IdleLauncher();

  @override
  Future<BookLaunchResult> open(String bookId) =>
      throw UnsupportedError('no player');

  @override
  Future<BookLaunchResult> resume(String bookId) =>
      throw UnsupportedError('no player');

  @override
  Future<void> unload(String bookId) async {}
}

/// One test's companion texts. [close] in a tear-down.
final class CompanionWiringRig {
  CompanionWiringRig._(this.dir);

  static Future<CompanionWiringRig> start() async => CompanionWiringRig._(
    await Directory.systemTemp.createTemp('golpo-companion-wiring-'),
  );

  final Directory dir;
  final FakeTextFilePicker picker = FakeTextFilePicker();
  final RecordingConfirmations confirmations = RecordingConfirmations();

  /// What the free-space probe answers; null: unknown.
  int? freeBytes;

  /// The storage root.
  String get root => dir.path;

  ProviderContainer? _container;
  ProviderContainer get container => _container!;

  /// Builds a provider scope like the app's. With [awaitLaunch] it waits for
  /// the start-up sweep.
  ///
  /// The match summary is overridden with "no summary" unless
  /// [realMatchSummary] (its database reads need real time, not fake async).
  Future<void> launch({
    bool awaitLaunch = true,
    bool realConfirmations = false,
    bool realMatchSummary = false,
    List<dynamic> overrides = const [],
  }) async {
    _container = ProviderContainer(
      overrides: [
        storageRootProvider.overrideWith((ref) async => AppStorageRoot(root)),
        firstFrameProvider.overrideWith((ref) async {}),
        pluginHostProvider.overrideWith(
          (ref) async => const PluginHostUnavailable(startFailedReason),
        ),
        quietConnectivityOverride(),
        quietExternalLinkLauncherOverride(),
        textFilePickerProvider.overrideWithValue(picker),
        if (!realConfirmations)
          companionTextConfirmationsProvider.overrideWithValue(confirmations),
        companionTextOptionsProvider.overrideWithValue(
          CompanionTextOptions(freeSpaceBytes: () async => freeBytes),
        ),
        bookLauncherProvider.overrideWithValue(const _IdleLauncher()),
        if (!realMatchSummary)
          chapterMatchSummaryProvider.overrideWith(
            (ref, bookId) => Stream<ChapterMatchSummary?>.value(null),
          ),
        ...overrides.cast(),
      ],
    );
    final composition = await container.read(
      companionTextCompositionProvider.future,
    );
    if (awaitLaunch) await composition.launch();
  }

  CompanionTextComposition get composition =>
      container.read(companionTextCompositionProvider).requireValue;

  /// The card's port, as the card reads it.
  CompanionTextCardPort get card =>
      container.read(companionTextCardPortProvider);

  /// The Unlinked texts list's port, as the screen reads it.
  UnlinkedTextsPort get unlinked => container.read(unlinkedTextsPortProvider);

  Future<LibraryDatabase> get database =>
      container.read(libraryDatabaseProvider.future);

  /// Kills the scope and builds a new one over the same folders.
  Future<void> relaunch() async {
    await _shutDown();
    await launch();
  }

  Future<void> _shutDown() async {
    final c = _container;
    if (c == null) return;
    _container = null;
    final composition = c.read(companionTextCompositionProvider).value;
    await composition?.dispose();
    final db = c.read(libraryDatabaseProvider).value;
    c.dispose();
    await db?.close();
  }

  Future<void> close() async {
    await _shutDown();
    await dir.delete(recursive: true);
  }

  /// A book in the library (no audio files: the link needs only the row).
  Future<String> addBook(String title) async {
    final repository = await container.read(libraryRepositoryProvider.future);
    return (await repository.createBook(NewBook(title: title))).id;
  }

  /// Writes [bytes] as [name] outside the storage root and makes the picker
  /// answer it next.
  Future<PickedTextFile> pickNext(String name, Uint8List bytes) async {
    final picks = Directory('${dir.path}-picks');
    await picks.create(recursive: true);
    addTearDown(() async {
      if (await picks.exists()) await picks.delete(recursive: true);
    });
    final file = File('${picks.path}/$name');
    await file.writeAsBytes(bytes);
    final picked = PickedTextFile(
      name: name,
      sizeBytes: bytes.length,
      path: file.path,
    );
    picker.next = picked;
    return picked;
  }

  /// The first card state of [bookId] that satisfies [test]; every state
  /// seen goes to [seen].
  Future<CompanionCardState> cardWhere(
    String bookId,
    bool Function(CompanionCardState state) test, {
    List<CompanionCardState>? seen,
  }) => card
      .watch(bookId)
      .map((s) {
        seen?.add(s);
        return s;
      })
      .firstWhere(test)
      .timeout(const Duration(seconds: 20));

  /// The first unlinked list that satisfies [test].
  Future<List<UnlinkedText>> unlinkedWhere(
    bool Function(List<UnlinkedText> list) test,
  ) => unlinked.watch().firstWhere(test).timeout(const Duration(seconds: 20));

  /// Folders under `Texts/` (one per stored text).
  List<String> textFolders() {
    final texts = Directory('$root/Texts');
    if (!texts.existsSync()) return const [];
    return [
      for (final e in texts.listSync())
        if (e is Directory) e.path.split('/').last,
    ]..sort();
  }

  /// Deletes [bookId] through the app's delete path.
  Future<DeleteResult> deleteBook(
    String bookId, {
    bool alsoDeleteText = false,
  }) => container.read(deleteBookProvider)(
    bookId,
    alsoDeleteText: alsoDeleteText,
  );
}

/// Adds the wiring EPUB to [bookId] through the card and waits until it is
/// linked; [seen] gets every card state on the way.
Future<CardLinked> addThroughCard(
  CompanionWiringRig rig,
  String bookId, {
  List<CompanionCardState>? seen,
  String name = 'Wiring.epub',
}) async {
  await rig.pickNext(name, wiringEpub());
  final linked = rig.cardWhere(bookId, (s) => s is CardLinked, seen: seen);
  final result = await rig.card.addFile(bookId);
  if (result != CardActionResult.done) throw StateError('add: $result');
  return (await linked) as CardLinked;
}
