// Reader security tests (add-companion-texts task 2.20; spec "Ebook content
// is never executed or fetched"; design D4 "Scripts, frames, objects, forms,
// remote URLs and event attributes are dropped at conversion, so the model
// cannot express them", D7 "Image.file" from the cache, D15 "no network
// calls from the reader, external links need confirmation").
//
// Hostile EPUB, MOBI and TXT books are generated in code, converted by the
// PRODUCTION converter on this isolate (the code the ingest isolate runs),
// read back from the cache it wrote and shown by the REAL reader
// (`ReaderScreenBody` and `ReaderView`). A recorder refuses and counts every
// HTTP client, socket and server socket for the whole of each test, and
// records every path turned into a File, so a canary file next to the book
// proves nothing outside the book is read.
@Tags(['security'])
@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/player/text/auto_scroll/auto_scroll_providers.dart';
import 'package:golpo/features/player/text/chrome/reader_chrome_providers.dart';
import 'package:golpo/features/player/text/chrome/reader_contents_sheet.dart'
    show readerContentsListKey;
import 'package:golpo/features/player/text/chrome/reader_screen_body.dart';
import 'package:golpo/features/player/text/chrome/reader_top_row.dart';
import 'package:golpo/features/player/text/follow_providers.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/features/player/text/reader/reader_layout.dart'
    show neutralizeForDisplay;
import 'package:golpo/features/player/text/reader/reader_source.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/features/player/text/reader_appearance_providers.dart';
import 'package:golpo/platform/external_links/external_link_providers.dart';
import 'package:golpo/platform/external_links/url_launcher_external_link_launcher.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

import '../../../support/chrome_harness.dart'
    show FakeCardPort, FakeReaderPositions, chromeBook;
import '../../../support/hostile_book_harness.dart';
import '../../../support/performance_budget.dart';
import '../../../theme/font_loader.dart';
import 'reader_fixtures.dart';

// ---------------------------------------------------------------------------
// Walking the model.

Iterable<TextBlock> _blocks(Iterable<TextBlock> blocks) sync* {
  for (final b in blocks) {
    yield b;
    switch (b) {
      case BlockQuoteBlock(:final blocks):
        yield* _blocks(blocks);
      case ListBlock(:final items):
        for (final i in items) {
          yield* _blocks(i.blocks);
        }
      default:
    }
  }
}

List<TextSpanNode> _spansOf(TextBlock b) => switch (b) {
  ParagraphBlock(:final spans) => spans,
  HeadingBlock(:final spans) => spans,
  TableBlock(:final rows) => [
    for (final r in rows)
      for (final c in r) ...c.spans,
  ],
  _ => const [],
};

Iterable<TextSpanNode> _spans(Iterable<TextSpanNode> spans) sync* {
  for (final s in spans) {
    yield s;
    switch (s) {
      case StyledSpan(:final children):
        yield* _spans(children);
      case LinkSpan(:final children):
        yield* _spans(children);
      case NoteReferenceSpan(:final children):
        yield* _spans(children);
      default:
    }
  }
}

Iterable<TextSpanNode> _allSpans(List<TextChapter> chapters) sync* {
  for (final c in chapters) {
    for (final b in _blocks(c.blocks)) {
      yield* _spans(_spansOf(b));
    }
  }
}

/// Every string the model holds: titles, text, alt text, paths, link
/// targets and anchor ids.
List<String> _strings(List<TextChapter> chapters, TextManifest? manifest) => [
  for (final c in chapters) ...[c.id, c.title],
  if (manifest != null) ...[
    for (final r in manifest.chapters) ...[r.id, r.title],
    ...?manifest.title == null ? null : [manifest.title!],
  ],
  for (final c in chapters)
    for (final b in _blocks(c.blocks)) ...[
      b.plainText,
      ...b.anchorIds,
      if (b is TextImageBlock) ...[b.path, b.altText],
    ],
  for (final s in _allSpans(chapters))
    switch (s) {
      TextRun(:final text) => text,
      LinkSpan(target: ExternalLinkTarget(:final url)) => url,
      LinkSpan(target: InternalLinkTarget(:final chapterId, :final anchorId)) =>
        '$chapterId#$anchorId',
      NoteReferenceSpan(:final target) =>
        '${target.chapterId}#${target.anchorId}',
      _ => '',
    },
];

List<String> _externalUrls(List<TextChapter> chapters) => [
  for (final s in _allSpans(chapters))
    if (s case LinkSpan(target: ExternalLinkTarget(:final url))) url,
];

List<InternalLinkTarget> _internalTargets(List<TextChapter> chapters) => [
  for (final s in _allSpans(chapters))
    if (s case LinkSpan(target: final InternalLinkTarget t)) t,
  for (final s in _allSpans(chapters))
    if (s case NoteReferenceSpan(:final target)) target,
];

List<TextImageBlock> _images(List<TextChapter> chapters) => [
  for (final c in chapters) ..._blocks(c.blocks).whereType<TextImageBlock>(),
];

void _expectNoMarker(Iterable<String> strings) {
  for (final s in strings) {
    expect(s, isNot(contains(hostileMarker)), reason: 'survived: "$s"');
    expect(s.toLowerCase(), isNot(contains('javascript')), reason: s);
    expect(s, isNot(contains('tracker.example')), reason: s);
  }
}

// ---------------------------------------------------------------------------
// Rendering.

/// Every text drawn on screen, from the RichText widgets.
List<String> _renderedText(WidgetTester tester) => [
  for (final r in tester.widgetList<RichText>(find.byType(RichText)))
    r.text.toPlainText(),
];

/// Every widget that could host web content or a platform view.
final Finder _webOrPlatformViews = find.byWidgetPredicate((w) {
  final type = w.runtimeType.toString();
  return w is PlatformViewLink ||
      w is AndroidView ||
      w is UiKitView ||
      w is AppKitView ||
      w is HtmlElementView ||
      type.contains('WebView') ||
      type.contains('Html');
});

/// A launch the real launcher handed to the system.
typedef _Launch = ({Uri address, LaunchMode mode});

/// The composed reader (`ReaderScreenBody`: chrome, contents, `ReaderView`)
/// over [source], opening confirmed links through the REAL
/// [UrlLauncherExternalLinkLauncher] with the system call recorded.
final class _SecurityRig {
  _SecurityRig(this.source, {this.title = 'Hostile book'});

  final FakeReaderSource source;
  final String title;
  final List<_Launch> launches = [];
  final positions = FakeReaderPositions();

  ReaderController get controller => _controller!;
  ReaderController? _controller;

  Future<void> pump(WidgetTester tester) async {
    await ensureGolpoFonts();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    tester.view
      ..physicalSize = const Size(400, 800)
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      (message) async => null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(
            SystemChannels.accessibility,
            null,
          ),
    );
    final launcher = UrlLauncherExternalLinkLauncher.withLaunch((
      address,
      mode,
    ) async {
      launches.add((address: address, mode: mode));
      return true;
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          readerLinkProvider.overrideWith(
            (ref, id) =>
                Stream.value(ReaderLink(textId: 'text-hostile', title: title)),
          ),
          readerOpenFactoryProvider.overrideWith(
            (ref) async =>
                (textId) =>
                    (void Function(double?) progress) =>
                        Future.value(ReaderOpened(source)),
          ),
          readerPositionsProvider.overrideWith((ref) async => positions),
          followMatchesProvider.overrideWith(
            (ref, id) => const Stream<FollowMatches>.empty(),
          ),
          followAudioChapterProvider.overrideWith((ref, id) => null),
          autoScrollPlaybackProvider.overrideWith((ref, id) => null),
          readerAppearanceProvider.overrideWith(
            (ref) => Stream.value(
              const ReaderAppearance(typeface: ReaderTypeface.sans),
            ),
          ),
          companionTextCardPortProvider.overrideWithValue(FakeCardPort()),
          externalLinkLauncherProvider.overrideWithValue(launcher),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: GolpoTheme.dark(),
          home: const Scaffold(body: ReaderScreenBody(bookId: chromeBook)),
        ),
      ),
    );
    await settle(tester);
    _controller = tester.widget<ReaderView>(find.byType(ReaderView)).controller;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Shows chapter [index] from its start.
  Future<void> showChapter(WidgetTester tester, int index) async {
    await controller.jumpTo(TextLocation(chapterIndex: index));
    await settle(tester);
  }

  /// Taps the text [text] (a link or a plain word) and settles.
  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tapOnText(find.textRange.ofSubstring(text));
    await settle(tester);
  }

  /// Closes whatever bottom sheet is open.
  Future<void> dismissSheet(WidgetTester tester) async {
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).last);
    navigator.maybePop();
    await settle(tester);
  }
}

/// A source over chapters already in memory whose images resolve to
/// [imageDirectory] by the same rule as the production opener
/// (`OpenedCompanionText.imageFile`).
FakeReaderSource _sourceOf(List<TextChapter> chapters, String imageDirectory) =>
    FakeReaderSource(chapters, imageDirectory: imageDirectory);

/// A chapter of one paragraph holding [spans].
TextChapter _paragraphChapter(String id, List<TextSpanNode> spans) =>
    TextChapter(id: id, title: id, blocks: [ParagraphBlock(spans)]);

/// Generous wall-clock budget for laying out one hostile paragraph on a
/// loaded test machine; a hang takes minutes.
final _layoutBudget = budget(const Duration(seconds: 20));

// ---------------------------------------------------------------------------

void main() {
  late Directory root;
  late String canary;
  late ConvertedHostileBook epub;
  late ConvertedHostileBook mobi;
  late ConvertedHostileBook txt;
  late ConvertedHostileBook entities;
  final converting = NetworkRecorder();

  setUpAll(() async {
    final folder = await hostileFolder();
    root = folder.root;
    canary = folder.canary;
    Future<ConvertedHostileBook> convert(String name, List<int> bytes) async {
      final dir = Directory('${root.path}/${name.split('.').first}');
      await dir.create();
      return convertHostileBook(dir, name, bytes, recorder: converting);
    }

    epub = await convert('Hostile.epub', hostileEpub(canary));
    mobi = await convert('Hostile.mobi', hostileMobi(canary));
    txt = await convert('Hostile.txt', hostileTxt(canary));
    entities = await convert('Entities.epub', externalEntityEpub(canary));
  });

  tearDownAll(() async => root.delete(recursive: true));

  /// A recorder installed for the whole of the test.
  NetworkRecorder monitor() {
    final r = NetworkRecorder()..install();
    addTearDown(r.uninstall);
    return r;
  }

  testWidgets('the recorder refuses and counts HTTP clients, sockets and '
      'network images', (tester) async {
    final net = monitor();
    expect(HttpClient.new, throwsStateError);
    expect(() => Socket.connect('example.org', 443), throwsStateError);
    File('/nowhere/seen');
    expect(net.attempts, ['http', 'socket example.org:443']);
    expect(net.paths, contains('/nowhere/seen'));
  });

  group('conversion by the production converter', () {
    test('the three hostile books convert with zero network attempts', () {
      expect(epub.result, isA<TextPrepared>());
      expect(mobi.result, isA<TextPrepared>());
      expect(txt.result, isA<TextPrepared>());
      expect(converting.attempts, isEmpty);
    });

    test('the converter reads only the picked file and its staging folder, '
        'and never the canary', () {
      for (final book in [epub, mobi, txt, entities]) {
        for (final path in book.fileSystem.reads) {
          expect(
            path == book.sourcePath ||
                path.startsWith('${book.stagingDirectory}/') ||
                path == book.stagingDirectory,
            isTrue,
            reason: 'read outside the book: $path',
          );
        }
        for (final path in book.fileSystem.writes) {
          expect(path, startsWith(book.stagingDirectory), reason: path);
        }
      }
      expect(converting.paths, isNot(contains(canary)));
      expect(
        converting.paths.where((p) => p.contains('canary')),
        isEmpty,
        reason: 'a path naming the canary was opened',
      );
    });

    test('no script, handler, frame, object, form or remote reference '
        'survives anywhere in the EPUB model', () {
      _expectNoMarker(_strings(epub.chapters, epub.manifest));
      final text = epub.chapters
          .expand((c) => c.blocks)
          .map((b) => b.plainText)
          .join('\n');
      for (final kept in [
        'Visible script text.',
        'Visible handler text.',
        'Visible js link',
        'Visible tab link',
        'Visible xlink',
        'Visible styled text.',
        'Visible class text.',
        'Visible network text.',
        'Visible background text.',
        'Visible beacon text.',
        'Target paragraph.',
      ]) {
        expect(text, contains(kept));
      }
    });

    test('the EPUB keeps exactly its four spine chapters; the remote spine '
        'item and contents entries are gone', () {
      expect(epub.manifest!.chapters.map((c) => c.id).length, 4);
      expect(epub.chapters.map((c) => c.title).toList(), hasLength(4));
    });

    test('the only external links are the http and https addresses with a '
        'host, without user info or unsafe characters', () {
      expect(
        _externalUrls(epub.chapters),
        unorderedEquals([
          hostileWebLink,
          hostilePlainHttpLink,
          'https://evil.example/login',
        ]),
      );
      for (final url in _externalUrls([
        ...epub.chapters,
        ...mobi.chapters,
        ...txt.chapters,
      ])) {
        expect(classifyExternalLink(url).canOpen, isTrue, reason: url);
      }
    });

    test('every internal link targets a chapter of this book', () {
      final ids = {for (final c in epub.chapters) c.id};
      final targets = _internalTargets(epub.chapters);
      expect(targets, isNotEmpty);
      for (final t in targets) {
        expect(ids, contains(t.chapterId), reason: '$t');
      }
      // "another text", "another book", "an absolute path" and "a missing
      // chapter" are plain text.
      final linksChapter = epub.chapters[2];
      final linkTexts = [
        for (final s in _allSpans([linksChapter]))
          if (s is LinkSpan) s.plainText,
      ];
      for (final plain in [
        'another text',
        'another book',
        'an absolute path',
        'a missing chapter',
      ]) {
        expect(linkTexts, isNot(contains(plain)));
      }
      expect(linkTexts, contains('the target'));
      for (var i = 0; i < hostileBlockedLinks.length; i++) {
        expect(linkTexts, isNot(contains('Blocked link $i')));
      }
    });

    test('only the book\'s own image is kept: no remote, escaping or bomb '
        'image', () {
      final images = _images(epub.chapters);
      expect(images.map((i) => i.altText).toSet(), {
        'A picture',
        'The book picture',
        // A local manifest item whose fallback is remote: the local file.
        'Local item picture',
      });
      for (final i in images) {
        expect(TextImageBlock.isSafePath(i.path), isTrue, reason: i.path);
        expect(
          File('${epub.chaptersDirectory}/${i.path}').existsSync(),
          isTrue,
        );
      }
      // The cache holds only images of the book.
      final stored = Directory('${epub.chaptersDirectory}/img')
          .listSync()
          .whereType<File>()
          .toList();
      expect(stored, hasLength(images.map((i) => i.path).toSet().length));
    });

    test('an EPUB with external entities is refused; nothing is fetched or '
        'read outside it', () {
      expect(entities.result, isA<TextPrepareRefused>());
      expect(entities.chapters, isEmpty);
    });

    test('the MOBI keeps its text and one web link; nothing hostile '
        'survives', () {
      _expectNoMarker(_strings(mobi.chapters, mobi.manifest));
      final text = mobi.chapters
          .expand((c) => c.blocks)
          .map((b) => b.plainText)
          .join('\n');
      expect(text, contains('Visible mobi text.'));
      expect(text, contains('Visible handler text.'));
      expect(_externalUrls(mobi.chapters), ['https://example.org/mobi']);
      expect(_images(mobi.chapters), isEmpty);
    });

    test('the TXT is only text: no link, no image, markup shown as words', () {
      expect(_externalUrls(txt.chapters), isEmpty);
      expect(_internalTargets(txt.chapters), isEmpty);
      expect(_images(txt.chapters), isEmpty);
      final text = txt.chapters
          .expand((c) => c.blocks)
          .map((b) => b.plainText)
          .join('\n');
      expect(text, contains('<script>'));
      expect(text, isNot(contains('\u0007')));
    });
  });

  group('the real reader over the converted books', () {
    testWidgets('every chapter of every book renders with zero network '
        'attempts, no web or platform view and no hostile marker', (
      tester,
    ) async {
      final net = monitor();
      for (final book in [epub, mobi, txt]) {
        final rig = _SecurityRig(
          _sourceOf(book.chapters, book.chaptersDirectory),
        );
        await rig.pump(tester);
        final seen = <String>[];
        for (var c = 0; c < book.chapters.length; c++) {
          await rig.showChapter(tester, c);
          for (var i = 0; i < 4; i++) {
            seen.addAll(_renderedText(tester));
            await tester.drag(
              find.byType(CustomScrollView),
              const Offset(0, -600),
              warnIfMissed: false,
            );
            await rig.settle(tester);
          }
          seen.addAll(_renderedText(tester));
          expect(_webOrPlatformViews, findsNothing);
        }
        // A TXT shows its markup as words (it is plain text); the EPUB and
        // MOBI must show none of it.
        if (book != txt) {
          for (final s in seen) {
            expect(s, isNot(contains(hostileMarker)), reason: s);
          }
        }
        expect(rig.launches, isEmpty);
        await tester.pumpWidget(const SizedBox());
      }
      expect(net.attempts, isEmpty);
      expect(net.paths.where((p) => p.contains('canary')), isEmpty);
    });

    testWidgets('only the book picture is drawn, from the text\'s own cache '
        'folder; remote and escaping images draw nothing', (tester) async {
      final net = monitor();
      final rig = _SecurityRig(
        _sourceOf(epub.chapters, epub.chaptersDirectory),
      );
      await rig.pump(tester);
      final files = <String>{};
      for (final c in [0, 1]) {
        await rig.showChapter(tester, c);
        for (var i = 0; i < 4; i++) {
          for (final image in tester.widgetList<Image>(find.byType(Image))) {
            var provider = image.image;
            if (provider is ResizeImage) provider = provider.imageProvider;
            expect(provider, isA<FileImage>());
            files.add((provider as FileImage).file.path);
          }
          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, -500),
            warnIfMissed: false,
          );
          await rig.settle(tester);
        }
      }
      expect(files, isNotEmpty);
      for (final f in files) {
        expect(f, startsWith('${epub.chaptersDirectory}/img/'));
      }
      expect(net.attempts, isEmpty);
      for (final p in net.paths) {
        expect(p, isNot(contains('canary')));
      }
    });

    testWidgets('an https link asks first, shows the full address and its '
        'site; Cancel opens nothing; Open opens it once in the system '
        'browser', (tester) async {
      final net = monitor();
      final rig = _SecurityRig(
        _sourceOf(epub.chapters, epub.chaptersDirectory),
      );
      await rig.pump(tester);
      await rig.showChapter(tester, 2);

      await rig.tapText(tester, 'the web page');
      expect(find.byType(ExternalLinkSheet), findsOneWidget);
      expect(
        tester.widget<SelectableText>(find.byKey(externalLinkAddressKey)).data,
        hostileWebLink,
      );
      expect(find.text('Site: example.org'), findsOneWidget);
      expect(rig.launches, isEmpty, reason: 'opened before confirming');

      await tester.tap(find.byKey(externalLinkCancelKey));
      await rig.settle(tester);
      expect(find.byType(ExternalLinkSheet), findsNothing);
      expect(rig.launches, isEmpty, reason: 'Cancel opened the link');

      await rig.tapText(tester, 'the web page');
      await tester.tap(find.byKey(externalLinkOpenKey));
      await rig.settle(tester);
      expect(rig.launches, [
        (
          address: Uri.parse(hostileWebLink),
          mode: LaunchMode.externalApplication,
        ),
      ]);
      expect(net.attempts, isEmpty);
    });

    testWidgets('a plain http link warns that it is not encrypted', (
      tester,
    ) async {
      final net = monitor();
      final rig = _SecurityRig(
        _sourceOf(epub.chapters, epub.chaptersDirectory),
      );
      await rig.pump(tester);
      await rig.showChapter(tester, 2);
      await rig.tapText(tester, 'the plain page');
      expect(
        tester.widget<SelectableText>(find.byKey(externalLinkAddressKey)).data,
        hostilePlainHttpLink,
      );
      expect(
        find.text('This address is not encrypted (http).'),
        findsOneWidget,
      );
      await rig.dismissSheet(tester);
      expect(rig.launches, isEmpty);
      expect(net.attempts, isEmpty);
    });

    testWidgets('link text that names another site: the sheet shows the '
        'real address and host', (tester) async {
      final net = monitor();
      final rig = _SecurityRig(
        _sourceOf(epub.chapters, epub.chaptersDirectory),
      );
      await rig.pump(tester);
      await rig.showChapter(tester, 2);
      await rig.tapText(tester, 'https://good.example/login');
      expect(
        tester.widget<SelectableText>(find.byKey(externalLinkAddressKey)).data,
        'https://evil.example/login',
      );
      expect(find.text('Site: evil.example'), findsOneWidget);
      await rig.dismissSheet(tester);
      expect(rig.launches, isEmpty);
      expect(net.attempts, isEmpty);
    });

    testWidgets('links the converter refused are plain words: tapping them '
        'opens no confirmation and launches nothing', (tester) async {
      final net = monitor();
      final rig = _SecurityRig(
        _sourceOf(epub.chapters, epub.chaptersDirectory),
      );
      await rig.pump(tester);
      await rig.showChapter(tester, 2);
      for (final text in [
        'Blocked link 0',
        'Blocked link 6',
        'another text',
        'another book',
        'an absolute path',
      ]) {
        await rig.tapText(tester, text);
        expect(find.byType(ExternalLinkSheet), findsNothing, reason: text);
        // A plain word offers the paragraph actions; close them.
        await rig.dismissSheet(tester);
      }
      expect(rig.launches, isEmpty);
      expect(net.attempts, isEmpty);
    });

    testWidgets('an internal link stays in the book', (tester) async {
      final net = monitor();
      final rig = _SecurityRig(
        _sourceOf(epub.chapters, epub.chaptersDirectory),
      );
      await rig.pump(tester);
      await rig.showChapter(tester, 2);
      await rig.tapText(tester, 'the target');
      expect(find.byType(ExternalLinkSheet), findsNothing);
      expect(rig.controller.currentChapter, 3);
      expect(rig.controller.canGoBack, isTrue);
      expect(rig.launches, isEmpty);
      expect(net.attempts, isEmpty);
    });

    testWidgets('direction, zero-width and control characters in titles do '
        'not reach the chrome or the contents', (tester) async {
      final net = monitor();
      final rig = _SecurityRig(
        _sourceOf(epub.chapters, epub.chaptersDirectory),
        title: 'Hostile \u202Ekoob\u202C\u200B\u0007 title',
      );
      await rig.pump(tester);
      final shown = <String>[];
      for (var c = 0; c < epub.chapters.length; c++) {
        await rig.showChapter(tester, c);
        shown.add(tester.widget<Text>(find.byKey(readerChapterTitleKey)).data!);
      }
      await tester.tap(find.byKey(readerContentsButtonKey));
      await rig.settle(tester);
      final contents = find.descendant(
        of: find.byKey(readerContentsListKey),
        matching: find.byType(RichText),
      );
      expect(contents, findsWidgets);
      for (final r in tester.widgetList<RichText>(contents)) {
        shown.add(r.text.toPlainText());
      }
      final hidden = RegExp(
        '[\u0000-\u0008\u000B-\u001F\u007F\u200B-\u200F\u202A-\u202E'
        '\u2066-\u2069\uFEFF]',
      );
      for (final s in shown) {
        expect(hidden.hasMatch(s), isFalse, reason: 'shown: $s');
      }
      expect(shown, contains('Script evil'));
      expect(net.attempts, isEmpty);
    });
  });

  group('a tampered cache: the reader refuses on its own', () {
    testWidgets('no address but http and https with a host is ever offered '
        'or opened', (tester) async {
      final net = monitor();
      final chapters = [
        for (var i = 0; i < hostileBlockedLinks.length; i++)
          _paragraphChapter('c$i', [
            const TextRun('Tap '),
            LinkSpan(ExternalLinkTarget(hostileBlockedLinks[i]), [
              TextRun('tampered $i.'),
            ]),
            const TextRun(' now.'),
          ]),
      ];
      final rig = _SecurityRig(_sourceOf(chapters, '/nonexistent'));
      await rig.pump(tester);
      for (var i = 0; i < chapters.length; i++) {
        await rig.showChapter(tester, i);
        await rig.tapText(tester, 'tampered $i.');
        expect(
          find.byType(ExternalLinkSheet),
          findsNothing,
          reason: hostileBlockedLinks[i],
        );
      }
      expect(rig.launches, isEmpty);
      expect(net.attempts, isEmpty);
    });

    testWidgets('look-alike addresses: the sheet warns and shows the real '
        'host; hidden characters in the path are made visible', (tester) async {
      final net = monitor();
      const cases = <(String, String, String?)>[
        // (address, expected site line, expected warning start)
        (
          'https://xn--pple-43d.com/',
          'Site: xn--pple-43d.com',
          'The site name uses international characters',
        ),
        (
          'https://\u0430pple.com/',
          'Site: xn--pple-43d.com',
          'The site name mixes letters',
        ),
        ('https://evil.example\\@good.example/', 'Site: evil.example', null),
        ('https://good.example#@evil.example', 'Site: good.example', null),
        ('https://example.org/\u200Bpath', 'Site: example.org', null),
      ];
      final chapters = [
        for (var i = 0; i < cases.length; i++)
          _paragraphChapter('c$i', [
            LinkSpan(ExternalLinkTarget(cases[i].$1), [
              TextRun('look-alike $i'),
            ]),
          ]),
      ];
      final rig = _SecurityRig(_sourceOf(chapters, '/nonexistent'));
      await rig.pump(tester);
      for (var i = 0; i < cases.length; i++) {
        final (address, site, warning) = cases[i];
        await rig.showChapter(tester, i);
        await rig.tapText(tester, 'look-alike $i');
        expect(find.byType(ExternalLinkSheet), findsOneWidget, reason: address);
        expect(find.text(site), findsOneWidget, reason: address);
        if (warning != null) {
          expect(find.textContaining(warning), findsOneWidget, reason: address);
        }
        final shown = tester
            .widget<SelectableText>(find.byKey(externalLinkAddressKey))
            .data!;
        expect(shown, neutralizeForDisplay(address));
        expect(shown, isNot(contains('\u200B')));
        await rig.dismissSheet(tester);
      }
      expect(rig.launches, isEmpty);
      expect(net.attempts, isEmpty);
    });

    testWidgets('a host written with invisible or direction marks shows '
        'them visibly on the site line', (tester) async {
      final net = monitor();
      const addresses = [
        'https://example.org\u061C.evil.example/',
        'https://good.example\u200B.evil.example/',
        'https://good.example\u2060.evil.example/',
        'https://good.example\uFEFF.evil.example/',
      ];
      final rig = _SecurityRig(
        _sourceOf([
          for (var i = 0; i < addresses.length; i++)
            _paragraphChapter('c$i', [
              LinkSpan(ExternalLinkTarget(addresses[i]), [
                TextRun('[marked $i]'),
              ]),
            ]),
        ], '/nonexistent'),
      );
      await rig.pump(tester);
      final invisible = RegExp('[\u061C\u200B-\u200F\u2060-\u2069\uFEFF]');
      for (var i = 0; i < addresses.length; i++) {
        await rig.showChapter(tester, i);
        await rig.tapText(tester, '[marked $i]');
        final site = find.textContaining('Site: ');
        if (site.evaluate().isNotEmpty) {
          final line = tester.widget<Text>(site).data!;
          expect(invisible.hasMatch(line), isFalse, reason: line);
          expect(line, contains('evil.example'));
        }
        await rig.dismissSheet(tester);
      }
      expect(rig.launches, isEmpty);
      expect(net.attempts, isEmpty);
    });

    testWidgets(
      'a host with a look-alike slash is shown in the form the browser '
      'opens, or the link is refused (TXT-220-3)',
      (tester) async {
        // FINDING TXT-220-3 (low, spoofing): the sheet shows a host written
        // in other characters as those characters, with the "international
        // characters" warning, but not in the ASCII (punycode) form the
        // browser opens. "https://good.example\u2215login.evil.example/"
        // (U+2215 DIVISION SLASH) reads on the site line as
        // "good.example/login.evil.example", while the browser opens a
        // subdomain of evil.example. The warning text also says the name is
        // "shown above as its plain-letter form", which is not true for such
        // a host. Fix (lead): show the IDNA ASCII form, or refuse a host
        // with non-ASCII characters.
        final rig = _SecurityRig(
          _sourceOf([
            _paragraphChapter('c0', [
              const LinkSpan(
                ExternalLinkTarget(
                  'https://good.example\u2215login.evil.example/',
                ),
                [TextRun('[slash]')],
              ),
            ]),
          ], '/nonexistent'),
        );
        await rig.pump(tester);
        await rig.tapText(tester, '[slash]');
        // Task 2.28: the encoder cannot say what a browser makes of U+2215
        // in a host, so the link is refused (the finding allows "or refuse"):
        // no sheet, so no host line that could mislead, and nothing launched.
        expect(find.byType(ExternalLinkSheet), findsNothing);
        expect(find.textContaining('Site: '), findsNothing);
        expect(find.textContaining('\u2215'), findsNothing);
        expect(rig.launches, isEmpty);
      },
    );

    testWidgets('the longest allowed address is shown in full', (tester) async {
      final net = monitor();
      const head = 'https://example.org/';
      final address =
          head + 'a' * (CompanionTextLimits.maxExternalUrlChars - head.length);
      final rig = _SecurityRig(
        _sourceOf([
          _paragraphChapter('c0', [
            LinkSpan(ExternalLinkTarget(address), [const TextRun('[longest]')]),
          ]),
          _paragraphChapter('c1', [
            LinkSpan(ExternalLinkTarget('${address}a'), [
              const TextRun('[too long]'),
            ]),
          ]),
        ], '/nonexistent'),
      );
      await rig.pump(tester);
      await rig.tapText(tester, '[longest]');
      expect(
        tester.widget<SelectableText>(find.byKey(externalLinkAddressKey)).data,
        address,
      );
      await rig.dismissSheet(tester);
      await rig.showChapter(tester, 1);
      await rig.tapText(tester, '[too long]');
      expect(find.byType(ExternalLinkSheet), findsNothing);
      expect(rig.launches, isEmpty);
      expect(net.attempts, isEmpty);
    });

    testWidgets('image paths that leave the cache folder are never opened', (
      tester,
    ) async {
      final net = monitor();
      final escapes = [
        '../../canary.png',
        'img/../../canary.png',
        'img/../../../canary.png',
        canary,
        'file://$canary',
        'https://tracker.example/pixel.gif',
        '//tracker.example/pixel.gif',
        'img/sub/canary.png',
        'img/.canary.png',
        r'img\..\canary.png',
        'img/canary.png\u0000.png',
      ];
      final chapters = [
        TextChapter(
          id: 'c0',
          title: 'Images',
          blocks: [
            for (final p in escapes) TextImageBlock(path: p, altText: 'alt $p'),
          ],
        ),
      ];
      final rig = _SecurityRig(
        // Next to the canary (a String path: no File is made here).
        _sourceOf(
          chapters,
          '${canary.substring(0, canary.lastIndexOf('/'))}/cache',
        ),
      );
      await rig.pump(tester);
      expect(find.byType(Image), findsNothing);
      for (final p in net.paths) {
        expect(p, isNot(contains('canary')), reason: p);
      }
      expect(net.attempts, isEmpty);
    });

    testWidgets('an internal link to a chapter of another text goes nowhere', (
      tester,
    ) async {
      final net = monitor();
      final rig = _SecurityRig(
        _sourceOf([
          _paragraphChapter('c0', [
            const LinkSpan(InternalLinkTarget('../other-text/c0', 'x'), [
              TextRun('elsewhere'),
            ]),
          ]),
          _paragraphChapter('c1', [const TextRun('Second chapter.')]),
        ], '/nonexistent'),
      );
      await rig.pump(tester);
      await rig.tapText(tester, 'elsewhere');
      expect(find.byType(ExternalLinkSheet), findsNothing);
      expect(rig.controller.currentChapter, 0);
      expect(rig.controller.canGoBack, isFalse);
      expect(rig.launches, isEmpty);
      expect(net.attempts, isEmpty);
    });
  });

  group('hostile text does not hang the layout', () {
    List<TextSpanNode> links(int n) => [
      for (var i = 0; i < n; i++)
        LinkSpan(const ExternalLinkTarget('https://example.org/'), [
          TextRun('l$i '),
        ]),
    ];
    // (what, spans, semantics on, skip reason or null)
    final cases = <(String, List<TextSpanNode> Function(), bool, String?)>[
      // A 200,000 character word takes 9 to 16 s on the host (see FINDING
      // TXT-220-1); 50,000 stays well inside the budget.
      ('a 50,000 character word', () => [TextRun('W' * 50000)], true, null),
      (
        'a paragraph of 20,000 line breaks',
        () => [
          for (var i = 0; i < 20000; i++) ...[
            TextRun('line $i'),
            const LineBreakSpan(),
          ],
        ],
        true,
        null,
      ),
      (
        'a paragraph of 20,000 links, no screen reader',
        () => links(20000),
        false,
        null,
      ),
      (
        'a paragraph of 100,000 styled spans',
        () => [
          for (var i = 0; i < 50000; i++) ...[
            const StyledSpan(TextSpanStyle.strong, [TextRun('b')]),
            const StyledSpan(TextSpanStyle.emphasis, [TextRun('i ')]),
          ],
        ],
        true,
        // FINDING TXT-220-1 (fixed by task 2.27): this paragraph blocked the
        // UI isolate for 30 to 50 s. The converters now split a block over
        // CompanionTextLimits.maxSpansPerBlock before caching, and the
        // reader builds at most that many spans of one block (the rest is
        // plain text), as here, where the model reaches the reader directly.
        null,
      ),
      (
        'a paragraph of 20,000 links with a screen reader on',
        () => links(20000),
        true,
        // FINDING TXT-220-2 (fixed by task 2.27): with semantics on this
        // paragraph blocked the UI isolate for 3 min 40 s, every link being
        // a semantics node. The converters split a block over
        // CompanionTextLimits.maxLinksPerBlock, and the reader makes at most
        // that many links of one block (later ones are plain text and the
        // paragraph's hint says so).
        null,
      ),
    ];
    for (final (what, spans, semantics, skip) in cases) {
      testWidgets(
        '$what lays out in bounded time'
        '${skip == null ? '' : ' (skipped: $skip)'}',
        (tester) async {
          final net = monitor();
          final chapters = [
            _paragraphChapter('c0', [const TextRun('Before.')]),
            _paragraphChapter('c1', spans()),
          ];
          final watch = Stopwatch()..start();
          final rig = _SecurityRig(_sourceOf(chapters, '/nonexistent'));
          await rig.pump(tester);
          await rig.showChapter(tester, 1);
          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, -2000),
            warnIfMissed: false,
          );
          await rig.settle(tester);
          watch.stop();
          expect(watch.elapsed, lessThan(_layoutBudget));
          expect(net.attempts, isEmpty);
        },
        semanticsEnabled: semantics,
        skip: skip != null,
      );
    }
  });

  group('no web content and no fetching code in the reader', () {
    const webPackages = {
      'webview_flutter',
      'webview_flutter_android',
      'webview_flutter_wkwebview',
      'webview_flutter_platform_interface',
      'flutter_inappwebview',
      'flutter_web_auth_2',
      'flutter_web_auth_2_platform_interface',
      'desktop_webview_window',
      'flutter_html',
      'flutter_widget_from_html',
      'flutter_widget_from_html_core',
      'html',
      'http',
      'dio',
      'web',
      'web_socket_channel',
      'cached_network_image',
      'flutter_svg',
    };
    final readerFiles = [
      for (final dir in [
        'lib/features/player/text',
        'lib/platform/external_links',
      ])
        ...Directory(dir)
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))
            .map((f) => f.path),
    ];

    test('the only code the reader reaches that names a web view or HTML '
        'package is the plugin sign-in, through the app wiring', () {
      final reached = _importClosure(readerFiles);
      expect(reached.files.length, greaterThan(readerFiles.length));
      final importers = <String>{
        for (final MapEntry(key: file, value: pkgs)
            in reached.packagesOf.entries)
          if (pkgs.any(webPackages.contains)) file,
      };
      for (final f in importers) {
        expect(
          f,
          contains('/lib/features/plugins/sign_in/'),
          reason: '$f imports a web or HTML package',
        );
      }
      for (final lib in reached.dartLibraries) {
        expect([
          'dart:html',
          'dart:js',
          'dart:js_interop',
          'dart:js_util',
        ], isNot(contains(lib)));
      }
    });

    test('the reader\'s own code names no web view, platform view, network '
        'image or HTTP client, and launches only through the launcher', () {
      final symbols = RegExp(
        r'\b(NetworkImage|Image\.network|HttpClient|WebSocket|Socket|'
        r'PlatformViewLink|AndroidView|UiKitView|AppKitView|HtmlElementView|'
        r'WebViewWidget|WebViewController|InAppWebView|launchUrl|'
        r'launchUrlString|canLaunchUrl)\b',
      );
      expect(readerFiles, isNotEmpty);
      for (final f in readerFiles) {
        final source = File(f).readAsStringSync();
        for (final m in symbols.allMatches(source)) {
          final allowed =
              f.endsWith('url_launcher_external_link_launcher.dart') &&
              m.group(0) == 'launchUrl';
          expect(allowed, isTrue, reason: '$f names ${m.group(0)}');
        }
        if (!f.endsWith('url_launcher_external_link_launcher.dart')) {
          expect(source, isNot(contains('package:url_launcher')), reason: f);
        }
      }
      final launcher = File(
        'lib/platform/external_links/url_launcher_external_link_launcher.dart',
      ).readAsStringSync();
      expect(
        RegExp(r'LaunchMode\.\w+')
            .allMatches(launcher)
            .map((m) => m[0])
            .toSet(),
        {'LaunchMode.externalApplication'},
      );
    });
  });
}

/// Files of package `golpo` reachable by imports and exports from [roots],
/// with the other packages and `dart:` libraries they name.
({
  Set<String> files,
  Map<String, Set<String>> packagesOf,
  Set<String> dartLibraries,
})
_importClosure(Iterable<String> roots) {
  final files = <String>{};
  final packagesOf = <String, Set<String>>{};
  final dartLibraries = <String>{};
  final todo = [...roots];
  final directive = RegExp(
    r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"]''',
    multiLine: true,
  );
  while (todo.isNotEmpty) {
    final path = File(todo.removeLast()).absolute.path;
    if (!files.add(path)) continue;
    final source = File(path).readAsStringSync();
    for (final m in directive.allMatches(source)) {
      final uri = m.group(1)!;
      if (uri.startsWith('dart:')) {
        dartLibraries.add(uri);
      } else if (uri.startsWith('package:golpo/')) {
        todo.add('lib/${uri.substring('package:golpo/'.length)}');
      } else if (uri.startsWith('package:')) {
        (packagesOf[path] ??= {}).add(uri.substring(8, uri.indexOf('/')));
      } else {
        todo.add(File(path).parent.uri.resolve(uri).toFilePath());
      }
    }
  }
  return (files: files, packagesOf: packagesOf, dartLibraries: dartLibraries);
}
