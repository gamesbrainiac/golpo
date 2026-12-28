// What the pictures of the project's landing page are made of (task 7.40 of
// add-reference-plugins): public-domain books with our own covers, the
// LibriVox plugin as its manifest describes it, and a phone or tablet drawn
// at 2.5 or 2 device pixels per point. Nothing here is shared with another
// test: the screens are the real ones, only the data is chosen for the page.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../features/player/text/reader_fixtures.dart';
import '../support/device_fixtures.dart';
import '../support/library_harness.dart';
import '../support/player_ui_harness.dart';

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
