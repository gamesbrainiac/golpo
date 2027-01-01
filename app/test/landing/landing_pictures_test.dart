// The pictures of the project's landing page (task 7.40 of
// add-reference-plugins). Each test draws one real screen of the app in the
// dark theme with the bundled fonts, at 2.5 pixels per point on a phone and 2
// on a tablet, and compares it with goldens/<name>.png. Those files ARE the
// pictures the page shows: `make docs-site` copies them, so there is one copy.
// A changed screen therefore fails the normal check until its picture is
// renewed:
//   make landing-shots
// then look at the pictures (goldens/), and read the page's words again
// (docs/publishing-the-docs-site.md, "The landing page").
@Tags(['golden'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart'
    show playerCloseKey;
import 'package:golpo/features/player/recap/recap_tab.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/features/player/text/reader/reader_highlight.dart';
import 'package:golpo/features/player/text/reader_appearance_providers.dart';
import 'package:golpo/features/player/text/reader_appearance_sheet.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/add/offered_plugins.dart';
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart'
    show aiConsentSheetKey;
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show BundledPluginMode;
import 'package:material_ui/material_ui.dart';

import '../support/bookmark_harness.dart';
import '../support/downloads_harness.dart';
import '../support/highlighted_harness.dart';
import '../support/library_harness.dart';
import '../support/player_text_harness.dart';
import '../support/player_text_layout_harness.dart'
    show layoutScenario, readerController;
import '../support/player_ui_harness.dart';
import '../support/plugin_ui_harness.dart';
import '../support/recap_harness.dart';
import '../support/replace_unlink_harness.dart' show MemorySettingsStore;
import '../support/search_harness.dart';
import '../support/shell_harness.dart';
import '../support/sleep_timer_harness.dart';
import '../theme/font_loader.dart';
import 'landing_fixtures.dart';

Future<void> _picture(WidgetTester tester, String name) async {
  await settleForPicture(tester);
  await expectLater(wholeApp, matchesGoldenFile('goldens/$name.png'));
}

/// Opens the player on the Text tab at [size] over the Dracula text.
Future<void> _openDraculaText(WidgetTester tester, Size size) async {
  landingDevice(tester, size);
  layoutScenario.size = size;
  useDraculaPlayer();
  playerTextScenario
    ..source = draculaSource()
    ..positions.restoredAt = const TextLocation(
      chapterIndex: 0,
      blockIndex: 0,
      charOffset: 0,
    );
  await openPlayerWithText(tester);
  await tapTab(tester, playerTabTextKey);
  await settleText(tester);
}

void main() {
  setUpAll(() async {
    WidgetsApp.debugAllowBannerOverride = false;
    await loadGolpoFonts();
  });
  tearDownAll(() => WidgetsApp.debugAllowBannerOverride = true);

  for (final (name, size) in [
    ('phone', phoneWindow),
    ('tablet', tabletWindow),
  ]) {
    // The page shows the library on the tablet only; a phone picture of it would be an unused file.
    if (name == 'tablet') {
      testWidgets('library on a $name', (tester) async {
        landingDevice(tester, size);
        final sherlock = await testLibrary.addFolder('Sherlock Holmes');
        final train = await testLibrary.addFolder('For the train');
        for (final (title, percent) in [
          ('A Study in Scarlet', 100),
          ('The Sign of the Four', 60),
          ('The Valley of Fear', 0),
        ]) {
          await testLibrary.addBook(
            title,
            author: 'Arthur Conan Doyle',
            parentId: sherlock.id,
            percent: percent == 100 ? 99 : percent,
            finished: percent == 100,
          );
        }
        await testLibrary.addBook(
          'Three Men in a Boat',
          author: 'Jerome K. Jerome',
          parentId: train.id,
          percent: 30,
        );
        for (final (title, author, percent) in [
          ('Dracula', 'Bram Stoker', 62),
          ('Pride and Prejudice', 'Jane Austen', 100),
          ('Moby-Dick', 'Herman Melville', 41),
          ('Frankenstein', 'Mary Shelley', 8),
          ('The Time Machine', 'H. G. Wells', 0),
          ('Walden', 'Henry David Thoreau', 23),
          ('Middlemarch', 'George Eliot', 77),
          ('Jane Eyre', 'Charlotte Brontë', 0),
          if (name == 'tablet') ...[
            ('Little Women', 'Louisa May Alcott', 100),
            ('The Odyssey', 'Homer', 35),
            ('Emma', 'Jane Austen', 12),
            ('Around the World in Eighty Days', 'Jules Verne', 0),
            ('Great Expectations', 'Charles Dickens', 66),
            ('The Secret Garden', 'Frances Hodgson Burnett', 100),
          ],
        ]) {
          await testLibrary.addBook(
            title,
            author: author,
            coverPath: coverFor(title),
            percent: percent == 100 ? 99 : percent,
            finished: percent == 100,
            durationMs: 36000000,
          );
        }
        // The books whose text the page's other pictures show.
        await linkTextTo('Dracula');
        // One book plays: its tile stands first in its own colour, and the
        // mini player is under the shelf. The test player's files are an hour
        // long.
        final playing = await testLibrary.repository.createBook(
          NewBook(
            title: 'Treasure Island',
            author: 'Robert Louis Stevenson',
            coverPath: coverFor('Treasure Island'),
            files: const [
              NewBookFile(relativePath: 'a.mp3', durationMs: 3600000),
            ],
            chapters: [
              for (var i = 0; i < 34; i++)
                NewBookChapter(
                  title: 'Chapter ${i + 1}',
                  startMs: i * 3600000 ~/ 34,
                  endMs: (i + 1) * 3600000 ~/ 34,
                ),
            ],
          ),
        );
        testLibrary.bookIds['Treasure Island'] = playing.id;
        await testLibrary.progress.setPosition(playing.id, 3600000 * 54 ~/ 100);
        await testLibrary.progress.flush();
        await testLibrary.markPlayed('Treasure Island');
        await pumpGolpoApp(tester);
        await tester.tap(highlightedTile);
        await settlePlayer(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(playerCloseKey));
        await tester.pumpAndSettle();
        await _picture(tester, 'library-$name');
      });
    }

    testWidgets('player on a $name', (tester) async {
      landingDevice(tester, size);
      useDraculaPlayer();
      await ensurePlayerOpen(tester);
      await appEngine(tester).seek(const Duration(minutes: 18, seconds: 42));
      await settlePlayer(tester);
      await tester.pump(const Duration(seconds: 1));
      await _picture(tester, 'player-$name');
    });

    testWidgets('the found sentence on a $name', (tester) async {
      await _openDraculaText(tester, size);
      await appEngine(tester).seek(const Duration(minutes: 2, seconds: 16));
      await settlePlayer(tester);
      await tester.pump(const Duration(seconds: 1));
      readerController(tester).highlight(
        ReaderHighlightTarget(
          chapter: 0,
          block: name == 'phone' ? 0 : 2,
          word: name == 'phone' ? 40 : 14,
          sentence: true,
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await _picture(tester, 'text-found-$name');
      // The highlight fades after three seconds; let it, so no timer is left.
      await tester.pump(const Duration(seconds: 6));
    });
  }

  for (final (name, size) in [
    ('phone', phoneWindow),
    ('tablet', tabletWindow),
  ]) {
    testWidgets('the Recap tab on a $name', (tester) async {
      landingDevice(tester, size);
      await openDraculaRecap(tester);
      if (name == 'phone') {
        // Asked before the list is there, as the model was: afterwards Golpo
        // would ask about "R. M. Renfield, also called Renfield".
        await askRecapName(tester, 'Renfield');
        await tapRecap(tester, recapBackKey);
      }
      await tapRecap(tester, recapWriteKey);
      // The names come after the story by themselves, without a tap.
      expect(find.text('Jonathan Harker'), findsOneWidget);
      if (name == 'tablet') {
        // The tablet picture is about the chapters: all of them are in view.
        await tester.scrollUntilVisible(
          find.byKey(recapChapterKey(0)),
          200,
          scrollable: find
              .ancestor(
                of: find.byKey(recapListKey),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(find.byKey(recapChapterKey(0)));
      } else {
        await tester.ensureVisible(find.byKey(recapListKey));
      }
      await tester.pump();
      await _picture(tester, 'recap-$name');
      if (name == 'tablet') return;
      await tapRecap(tester, recapReadAllKey);
      expect(recapWords(tester, recapLabelKey), contains('by an AI'));
      await _picture(tester, 'recap-story');
      await tapRecap(tester, recapBackKey);
      // The list leads to the summary that is there.
      await tapRecap(tester, recapAllNamesKey);
      final renfield = find.text('R. M. Renfield');
      await tester.ensureVisible(renfield);
      await tester.tap(renfield);
      await settleRecap(tester);
      expect(find.text(recapDraculaRenfield), findsOneWidget);
      expect(recapWords(tester, recapLabelKey), contains('by an AI'));
      await _picture(tester, 'recap-person');
    });
  }

  testWidgets('the question before text is sent', (tester) async {
    landingDevice(tester, phoneWindow);
    final world = await openDraculaRecap(tester, consent: false);
    await tapRecap(tester, recapWriteKey);
    expect(find.byKey(aiConsentSheetKey), findsOneWidget);
    expect(world.asked, isEmpty);
    await _picture(tester, 'recap-consent');
  });

  testWidgets('the sleep timer', (tester) async {
    landingDevice(tester, phoneWindow);
    useDraculaPlayer();
    await startSleepTimer(tester, 15);
    await openSleepSheet(tester);
    await _picture(tester, 'sleep');
  });

  testWidgets('bookmarks with notes', (tester) async {
    landingDevice(tester, phoneWindow);
    useDraculaPlayer();
    final service = await loadBookWithoutBookmarks(tester);
    await addBookmark(
      tester,
      service,
      const Duration(minutes: 5),
      note: 'Recipe for Mina',
    );
    await addBookmark(
      tester,
      service,
      const Duration(minutes: 21),
      note: 'The Count at the door',
    );
    await addBookmark(
      tester,
      service,
      const Duration(minutes: 35),
      note: 'Read this again',
    );
    await addBookmark(tester, service, const Duration(minutes: 40), auto: true);
    await openBookmarkSheet(tester);
    await _picture(tester, 'bookmarks');
  });

  testWidgets('reading settings', (tester) async {
    landingDevice(tester, const Size(360, 760), cutout: true);
    // Sans: the serif of the app is the platform's own, which a test does not
    // have, so the picture would show a font that is not the app's.
    final store = MemorySettingsStore();
    await ReaderAppearanceSettings(store).save(
      const ReaderAppearance(
        fontStep: 4,
        typeface: ReaderTypeface.sans,
        lineSpacing: ReaderLineSpacing.normal,
        margin: ReaderMargin.medium,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          readerAppearanceSettingsProvider.overrideWith(
            (ref) async => ReaderAppearanceSettings(store),
          ),
        ],
        child: MaterialApp(
          theme: GolpoTheme.dark(),
          debugShowCheckedModeBanner: false,
          home: const Scaffold(body: SafeArea(child: ReaderAppearanceSheet())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _picture(tester, 'appearance');
  });

  testWidgets('search: the library and LibriVox', (tester) async {
    landingDevice(tester, phoneWindow);
    final manifest = libriVoxManifest();
    final plugin = ScenarioPlugin('LibriVox', id: manifest.id)
      ..version = manifest.version.toString()
      ..capabilities = {PluginCapability.search, PluginCapability.source}
      ..network = manifest.permissions.network
      ..signIn = const []
      ..secureStorage = false;
    pluginScenario.plugins.add(plugin);
    await testLibrary.addBook(
      'Dracula',
      author: 'Bram Stoker',
      coverPath: coverFor('Dracula'),
      percent: 40,
    );
    searchScenario.port.handlers[manifest.id] = (_) async =>
        const PluginSearchPageAnswer(
          PluginSearchPage(
            items: [
              PluginBookItem(
                id: 'dracula',
                title: 'Dracula',
                authors: ['Bram Stoker'],
                availability: FreeAvailability(),
                // The plugin sends it: the catalogue names an MP3 file for
                // every section.
                tags: ['MP3'],
              ),
              PluginBookItem(
                id: 'dracula-guest',
                title: 'Dracula’s Guest',
                authors: ['Bram Stoker'],
                availability: FreeAvailability(),
              ),
            ],
          ),
        );
    await openSearchTab(tester);
    await typeQuery(tester, 'dracula');
    await _picture(tester, 'search');
  });

  testWidgets('the prompt before Open Library is installed', (tester) async {
    landingDevice(tester, phoneWindow);
    pluginScenario
      ..bundledPlugins = BundledPluginMode.offer
      ..offered = {
        for (final manifest in [
          libriVoxManifest(),
          bundledManifest('org.golpo.openlibrary'),
        ])
          manifest.id: (name: manifest.name, sentence: manifest.description),
      };
    await openPluginScreen(tester, addScreenLocation);
    final screen = tester.element(find.byKey(offeredPluginsKey));
    showModalBottomSheet<void>(
      context: screen,
      isScrollControlled: true,
      useRootNavigator: true,
      useSafeArea: true,
      builder: (_) =>
          ConsentSheet(request: openLibraryConsent(), onAccept: () {}),
    ).ignore();
    await tester.pumpAndSettle();
    await tester.pump(consentArmDelay);
    await tester.pumpAndSettle();
    await _picture(tester, 'consent');
  });

  testWidgets('downloads', (tester) async {
    landingDevice(tester, phoneWindow);
    final s = downloadsScenario;
    const librivox = 'org.golpo.librivox';
    s.controller.set([
      s.item('Dracula', percent: 42, pluginId: librivox),
      s.item(
        'Frankenstein; or, The Modern Prometheus',
        state: DownloadEntryState.paused,
        percent: 40,
        pluginId: librivox,
      ),
      s.item(
        'Moby Dick',
        state: DownloadEntryState.waiting,
        reason: 'waiting-wifi',
        pluginId: librivox,
      ),
      s.item('Emma', state: DownloadEntryState.queued, pluginId: librivox),
    ]);
    await openDownloadsTab(tester);
    await _picture(tester, 'downloads');
  });
}
