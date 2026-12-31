// What the pictures of the project's landing page are made of (task 7.40 of
// add-reference-plugins): public-domain books with our own covers, the
// LibriVox plugin as its manifest describes it, and a phone or tablet drawn
// at 2.5 or 2 device pixels per point. Nothing here is shared with another
// test: the screens are the real ones, only the data is chosen for the page.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../features/player/text/reader_fixtures.dart';
import '../support/ai_server_harness.dart';
import '../support/device_fixtures.dart';
import '../support/library_harness.dart';
import '../support/player_text_harness.dart';
import '../support/player_ui_harness.dart';
import '../support/recap_harness.dart';
import '../support/shell_harness.dart';

/// Pixels per point of a phone picture.
const double phonePixelRatio = 2.5;

/// Pixels per point of a tablet picture.
const double tabletPixelRatio = 2;

const Size phoneWindow = Size(390, 844);
const Size tabletWindow = Size(1280, 800);

/// The cover files, relative to the test folder (run from `app/`).
const String coverFolder = 'test/landing/covers';

/// The covers by title, as file names in [coverFolder].
const Map<String, String> coverOf = {
  'Dracula': 'dracula',
  'Pride and Prejudice': 'pride',
  'Moby-Dick': 'moby',
  'Frankenstein': 'frankenstein',
  'The Time Machine': 'time',
  'Walden': 'walden',
  'Middlemarch': 'middlemarch',
  'Jane Eyre': 'jane',
  'Treasure Island': 'treasure',
  'Little Women': 'little',
  'The Odyssey': 'odyssey',
  'Emma': 'emma',
  'Around the World in Eighty Days': 'around',
  'Great Expectations': 'great',
  'The Secret Garden': 'secret',
};

/// The path (under the test storage root) of the cover of [title], whose
/// bytes are now in the test library; null for a title without a cover.
String? coverFor(String title) {
  final name = coverOf[title];
  if (name == null) return null;
  final path = 'covers/$name.png';
  testLibrary.coverFiles[path] = File('$coverFolder/$name.png')
      .readAsBytesSync();
  return path;
}

/// Phone or tablet, dark, at the picture's resolution, no system insets.
void landingDevice(WidgetTester tester, Size size, {bool cutout = false}) {
  tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  useDevice(
    tester,
    phone,
    size: size,
    landscape: size.width > size.height,
    cutout: cutout,
    pixelRatio: size.width > size.height ? tabletPixelRatio : phonePixelRatio,
  );
}

/// Lets images decode (that takes real time) and animations end, so the
/// picture shows the finished screen.
Future<void> settleForPicture(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump(const Duration(milliseconds: 80));
  }
}

/// The picture's finder: the whole app.
Finder get wholeApp => find.byType(MaterialApp).first;

/// The opening of Dracula (Bram Stoker, 1897; public domain), in the chapters
/// the player's two audio chapters are named after.
const List<String> draculaParagraphs = [
  '3 May. Bistritz.—Left Munich at 8:35 P.M., on 1st May, arriving at Vienna early next morning; should have arrived at 6:46, but train was an hour late. Buda-Pesth seems a wonderful place, from the glimpse which I got of it from the train and the little I could walk through the streets. I feared to go very far from the station, as we had arrived late and would start as near the correct time as possible.',
  'The impression I had was that we were leaving the West and entering the East; the most western of splendid bridges over the Danube, which is here of noble width and depth, took us among the traditions of Turkish rule.',
  'We left in pretty good time, and came after nightfall to Klausenburgh. Here I stopped for the night at the Hotel Royale. I had for dinner, or rather supper, a chicken done up some way with red pepper, which was very good but thirsty. (Mem., get recipe for Mina.) I asked the waiter, and he said it was called “paprika hendl,” and that, as it was a national dish, I should be able to get it anywhere along the Carpathians.',
  'I found my smattering of German very useful here; indeed, I don’t know how I should be able to get on without it.',
  'Having had some time at my disposal when in London, I had visited the British Museum, and made search among the books and maps in the library regarding Transylvania; it had struck me that some foreknowledge of the country could hardly fail to have some importance in dealing with a nobleman of that country.',
];

const List<String> draculaChapterTitles = [
  'Jonathan Harker’s Journal',
  'Mina Murray’s Journal',
];

/// Four chapters of Dracula's paragraphs, for the reader.
List<TextChapter> draculaChapters() => [
  for (var c = 0; c < 4; c++)
    TextChapter(
      id: 'c$c',
      title: const [
        'Jonathan Harker’s Journal',
        'Letters',
        'Mina Murray’s Journal',
        'Dr. Seward’s Diary',
      ][c],
      blocks: [
        for (var b = 0; b < 30; b++)
          ParagraphBlock([
            TextRun(draculaParagraphs[b % draculaParagraphs.length]),
          ], layout: BlockLayout.none),
      ],
    ),
];

/// The reader's source for [draculaChapters].
FakeReaderSource draculaSource() => FakeReaderSource(draculaChapters());

/// Sets the player scenario to Dracula with its cover and chapter names.
void useDraculaPlayer() {
  playerScenario
    ..title = 'Dracula'
    ..author = 'Bram Stoker'
    ..coverPath = coverFor('Dracula')
    ..chapterTitles = draculaChapterTitles;
}

/// The manifest of the first-party plugin [id], as the repository holds it,
/// parsed by the app's own parser.
PluginManifest bundledManifest(String id) {
  final json = jsonDecode(
    File('../plugins/$id/manifest.json').readAsStringSync(),
  );
  final parsed = PluginManifest.fromJson(json as Map<String, Object?>);
  return switch (parsed) {
    ManifestParsed(:final manifest) => manifest,
    _ => fail('the manifest of $id was refused: $parsed'),
  };
}

/// The LibriVox manifest.
PluginManifest libriVoxManifest() => bundledManifest('org.golpo.librivox');

/// A package shipped inside the app: what the store edition offers.
final class BundledOpenLibrarySource implements InstallSource {
  @override
  InstallSourceKind get kind => InstallSourceKind.bundled;

  @override
  String get origin => 'org.golpo.openlibrary';

  @override
  Stream<List<int>> open() => Stream.value(Uint8List(0));
}

/// What the app asks before it installs Open Library from its own list.
ConsentRequest openLibraryConsent() => ConsentRequest.of(
  manifest: bundledManifest('org.golpo.openlibrary'),
  trust: TrustLevel.firstParty,
  signer: null,
  source: BundledOpenLibrarySource(),
);

/// The first six chapters of Dracula, as the Recap pictures name them.
const List<String> recapDraculaTitles = [
  '1. Jonathan Harker’s Journal',
  '2. Jonathan Harker’s Journal',
  '3. Jonathan Harker’s Journal',
  '4. Jonathan Harker’s Journal',
  '5. Letters',
  '6. Mina Murray’s Journal',
];

/// Where the player stands in the Recap pictures: late in chapter 6. Every
/// summary below stops there.
const Duration recapDraculaPlace = Duration(minutes: 58, seconds: 12);

/// The names that occur in each chapter, for the text the service searches.
const List<String> _recapDraculaNames = [
  'Count Dracula',
  'Count Dracula',
  'Count Dracula',
  'Count Dracula',
  'Lucy Westenra Renfield',
  'Whitby Lucy Westenra Renfield',
];

/// Our own words, true to chapters 1 to 6 of the book.
const String recapDraculaStory =
    'Jonathan Harker, a young solicitor, travels to Transylvania to help '
    'Count Dracula buy a house near London. He soon finds that he is a '
    'prisoner in the castle. The Count has no reflection, climbs down the '
    'walls head first and lies in a box of earth by day. He leaves for '
    'England with fifty such boxes, and Harker decides to climb out.\n\n'
    'In England, Lucy Westenra gets three proposals in one day. She turns '
    'down Dr. Seward and Quincey Morris and accepts Arthur Holmwood.\n\n'
    'Mina Murray, who is engaged to Harker, joins Lucy in Whitby. Lucy has '
    'begun to walk in her sleep, and Mina worries because she hears so little '
    'from Jonathan.';

const String recapDraculaRenfield =
    'Renfield is a patient in the asylum that Dr. Seward runs. He is 59 years '
    'old and very strong.\n\n'
    'He catches flies and feeds them to spiders, then feeds the spiders to '
    'sparrows. He begs Dr. Seward for a kitten. When he does not get one, he '
    'eats the birds. Dr. Seward concludes that he wants to take in as many '
    'lives as he can.';

/// Opens the Recap tab over Dracula, heard up to [recapDraculaPlace], with an
/// AI server that is only an object. The address is in the domain reserved
/// for home networks, so it is nobody's.
Future<RecapWorld> openDraculaRecap(
  WidgetTester tester, {
  bool consent = true,
}) async {
  final world = recapWorld
    ..chapters = [
      for (final names in _recapDraculaNames)
        [
          for (var p = 0; p < 20; p++)
            '$names ${List.filled(46, 'word').join(' ')} end.',
        ],
    ]
    ..reply = (request) => request.instruction == SummaryInstructions.storySoFar
        ? recapDraculaStory
        : request.instruction == SummaryInstructions.character('Renfield')
        ? recapDraculaRenfield
        : 'A summary that no picture shows.';
  useDraculaPlayer();
  playerScenario
    ..chapterCount = recapDraculaTitles.length
    ..chapterTitles = recapDraculaTitles;
  await testLibrary.ready;
  await seedAiServer(
    world.secure,
    address: 'https://ai.home.arpa/v1',
    token: null,
    consent: consent,
  );
  await AiServerRecord(DriftSettingsStore(testLibrary.db)).markKept();
  await pumpGolpoApp(tester, overrides: world.overrides);
  await ensureBookLoaded(tester);
  world.bookId = appEngine(tester).state.bookId!;
  await appEngine(tester).pause();
  await testLibrary.db.customStatement(
    'INSERT INTO companion_texts '
    '(id, book_id, format, title, source_kind, size, sha256, '
    'converted_version, imported_at) '
    "VALUES (?, ?, 'txt', 'Dracula', 'device', 1, 'x', 1, 0)",
    [recapTextId, world.bookId],
  );
  await appEngine(tester).seek(recapDraculaPlace);
  await settlePlayer(tester);
  await world.play(recapDraculaPlace.inMilliseconds / recapChapterMs);
  await openPlayerWithText(tester);
  await openRecapTab(tester);
  return world;
}
