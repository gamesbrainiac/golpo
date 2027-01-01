// What the pictures of the project's landing page are made of (task 7.40 of
// add-reference-plugins): public-domain books with our own covers, the
// LibriVox plugin as its manifest describes it, and a phone or tablet drawn
// at 2.5 or 2 device pixels per point. Nothing here is shared with another
// test: the screens are the real ones, only the data is chosen for the page.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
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

/// Where the player stands in the Recap pictures: the last seconds of chapter
/// 6. All six chapters were heard, and every summary below ends with them.
const Duration recapDraculaPlace = Duration(minutes: 59, seconds: 48);

/// The names that occur in each chapter, for the text the service searches:
/// those of [_recapDraculaFound] that are in the novel's own chapter.
const List<String> _recapDraculaNames = [
  'Jonathan Harker, Count Dracula, Mina, Bistritz, Borgo Pass, Bukovina, '
      'Castle Dracula, Golden Krone Hotel, Mittel Land',
  'Jonathan Harker, Mr. Harker, Dracula, the Count, Mina, Peter Hawkins, '
      'Mr. Hawkins, Transylvania, London, Purfleet, Carfax, Exeter, Whitby',
  'Jonathan Harker, Count Dracula, the Count, Peter Hawkins, Mina, '
      'Samuel F. Billington, Herr Leutner, Attila, Bistritz',
  'Jonathan Harker, Dracula, the Count, Mina, Peter Hawkins, Mr. Hawkins, '
      'the Szgany, the Slovaks, Castle Dracula, Bistritz, London',
  'Mina Murray, Lucy Westenra, Jonathan, Dr. John Seward, Jack Seward, '
      'Mr. Holmwood, Arthur Holmwood, Quincey P. Morris, R. M. Renfield, '
      'Transylvania, Chatham Street',
  'Mina Murray, Lucy, Mr. Swales, Dr. Seward, Renfield, Jonathan, '
      'Mr. Hawkins, Arthur Holmwood, Mr. Holmwood, Mrs. Westenra, Whitby, '
      'Castle Dracula, Kettleness',
];

/// The model that wrote the two texts below; the label in the pictures names
/// it.
const String recapDraculaModel = 'gemma4:26b';

/// The story so far up to the end of chapter 6. Real output, word for word:
/// written by gemma4:26b on 2026-12-31 through Golpo's own summary service and
/// client, from chapters 1 to 6 of Project Gutenberg's ebook 345 (public
/// domain). Never edit it by hand: a picture that says "Written by an AI" must
/// show what the AI wrote. For another text, ask the model again.
const String recapDraculaStory =
    'Jonathan Harker travels through the Carpathian mountains to meet Count '
    'Dracula. During his journey, he encounters fearful locals and '
    'experiences a terrifying night trip through the mountains. Upon '
    'arriving at the castle, Harker meets the Count, who displays strange '
    'physical traits and immense strength. Harker soon realizes he is a '
    'prisoner. He observes that the Count has no reflection, and after a '
    "frightening incident involving a cut on Harker's face, the Count throws "
    'a shaving glass out of the window. Harker discovers the castle is a '
    'prison where all exits are locked. \n\n'
    "The Count monitors Harker's correspondence and Harker witnesses the "
    'Count crawling down a wall like a lizard. After a terrifying encounter '
    'with three young women, Harker remains trapped. The Count eventually '
    'departs with the Szgany, leaving Harker alone in the castle to attempt '
    'a perilous escape.\n\n'
    'In England, Mina Murray writes to Lucy Westenra about her work and her '
    'fiancé, Jonathan. Lucy shares news of various marriage proposals, '
    'including those from Dr. John Seward and Quincey Morris, before '
    'mentioning a third proposal. As Mina waits anxiously for news from '
    'Jonathan, she notes that Lucy has begun sleepwalking. Meanwhile, Dr. '
    'Seward observes the bizarre behavior of his patient, Renfield. As a '
    'storm approaches the coast, a Russian ship is seen navigating strangely '
    'at sea.';

/// About Renfield as a person; made in the same way, on the same day, from the
/// same six chapters.
const String recapDraculaRenfield =
    'Renfield is a fifty-nine-year-old patient of Dr. Seward. Described as a '
    'sanguine, strong, and morbidly excitable man, he exhibits selfishness '
    'and secrecy. He follows a settled scheme to absorb life forces by '
    'consuming various animals, such as flies, spiders, and birds. Dr. '
    'Seward classifies him as a zoöphagous maniac. While Renfield appears to '
    'have a love for animals, his behavior is seen as abnormally cruel or '
    'bizarre, leading the doctor to observe him closely.';

/// The people and places the same model found in each of the six chapters. Real
/// output, word for word (only empty lines are left out): gemma4:26b, 2027-01-01,
/// with Golpo's own instruction ([NameInstructions.chapter]) and the same text.
/// Golpo drops what is no name in the text, such as "the landlady".
const List<String> _recapDraculaFound = [
  '''
PERSON | Jonathan Harker | an Englishman traveling to meet Count Dracula
PERSON | Count Dracula; the Count | a nobleman living in a castle in Transylvania
PERSON | Mina | the woman to whom Jonathan Harker writes his journal
PERSON | the landlady; an old lady | a woman at the Golden Krone Hotel
PERSON | the landlord; an elderly man | the proprietor of the Golden Krone Hotel
PERSON | the driver; the coachman | a man who drives Harker through the pass
PERSON | a tall man; a stranger | a driver of a calèche with red eyes and sharp teeth
PLACE | Bistritz | a post town in Transylvania
PLACE | Borgo Pass | a mountain pass leading toward the castle
PLACE | Bukovina | a place where the coach travels
PLACE | Castle Dracula | the vast ruined castle where the journey ends
PLACE | Golden Krone Hotel | the hotel where Harker stays in Bistritz
PLACE | Mittel Land | the green sloping land with forests and hills''',
  '''
PERSON | Jonathan Harker; Mr. Harker | a solicitor who travels to Transylvania
PERSON | Dracula; the Count | a nobleman who hosts Jonathan Harker
PERSON | Mina | a woman whom Jonathan Harker mentions
PERSON | Peter Hawkins | a friend of the Count and Jonathan Harker
PERSON | Mr. Hawkins | a person who entrusted a letter to Jonathan Harker
PLACE | Transylvania | the region where the castle is located
PLACE | London | the city to which the Count intends to go
PLACE | Purfleet | the location of the estate to be purchased
PLACE | Carfax | the name of the estate in Purfleet
PLACE | Exeter | the place where Peter Hawkins is located
PLACE | Whitby | a place marked on an atlas by the Count''',
  '''
PERSON | Jonathan Harker; Harker | a man held prisoner in a castle
PERSON | Count Dracula; the Count | a nobleman who imprisons Jonathan Harker
PERSON | Peter Hawkins | a friend of Jonathan Harker
PERSON | Mina | a woman to whom Jonathan Harker writes
PERSON | Samuel F. Billington | a person receiving a letter in Whitby
PERSON | Herr Leutner | a person receiving a letter in Varna
PERSON | Attila | a historical figure mentioned by the Count
PERSON | the fair girl | a young woman who approaches the narrator
PERSON | the two dark women | women with aquiline noses and dark eyes
PLACE | the castle | the place where Jonathan Harker is imprisoned
PLACE | Bistritz | a place mentioned regarding the people's fear''',
  '''
PERSON | Jonathan Harker; Harker | a man held prisoner in a castle
PERSON | The Count; Dracula | a monster who keeps Harker captive
PERSON | Mina; Mina Harker | the woman to whom Harker writes letters
PERSON | Peter Hawkins; Mr. Hawkins | a friend of the Count to whom Harker writes
PERSON | The Szgany | a band of gipsies working at the castle
PERSON | The Slovaks | men who move heavy boxes at the castle
PERSON | The three women | ghostly figures that haunt the castle
PERSON | A woman | a distressed woman who cries for her child
PLACE | Castle Dracula | the location where Harker is imprisoned
PLACE | Bistritz | a place where the Count's letters are held
PLACE | London | the destination where the Count may go''',
  '''
PERSON | Mina; Mina Murray | an assistant schoolmistress and friend to Lucy
PERSON | Lucy; Lucy Westenra | a woman who receives three marriage proposals
PERSON | Jonathan; Jonathan Harker | Mina's fiancé who is traveling in Transylvania
PERSON | Dr. John Seward; Jack Seward | a doctor who runs a lunatic asylum
PERSON | Mr. Holmwood; Arthur; Arthur Holmwood | a man who introduced the doctor to Lucy
PERSON | Quincey P. Morris | an American who proposes to Lucy
PERSON | R. M. Renfield | a patient at the asylum with fixed ideas
PERSON | Mamma | the mother of Lucy and Arthur
PLACE | Transylvania | the place where Jonathan is traveling
PLACE | Chatham Street | the location from which Lucy writes her letter''',
  '''
PERSON | Mina Murray; Mina | a woman writing in a journal
PERSON | Lucy; Lucy Westenra | a woman who walks in her sleep
PERSON | Mr. Swales | an old man who tells legends and lies
PERSON | Dr. Seward | a doctor observing a patient
PERSON | Renfield | a patient who eats living creatures
PERSON | Jonathan; Jonathan Harker | a man who sent a strange letter
PERSON | Mr. Hawkins | a kind man who contacts Mina
PERSON | Arthur Holmwood; Mr. Holmwood | the fiancé of Lucy
PERSON | Mrs. Westenra | Lucy's mother
PERSON | the coastguard | a man watching a strange ship
PLACE | Whitby | the town where Mina and Lucy stay
PLACE | Castle Dracula | the place from which Jonathan wrote
PLACE | Kettleness | a headland near the sea''',
];

/// The answer that joined them ([NameInstructions.join]), word for word, of the
/// same model and day. The numbers after 21 are one lower than the model wrote:
/// the trial's list had "the fair girl" as number 22, which Golpo drops.
const String _recapDraculaJoined = '''
1, 25 | Jonathan Harker, an Englishman and Mina's fiancé who is held prisoner
2, 10 | Count Dracula, a nobleman and monster who imprisons Harker
3 | Mina Murray, a woman writing in a journal and assistant schoolmistress
11, 12 | Peter Hawkins, a friend of the Count who entrusted a letter
19 | Samuel F. Billington, a person receiving a letter in Whitby
20 | Herr Leutner, a person receiving a letter in Varna
21 | Attila, a historical figure mentioned by the Count
22 | The Szgany, a band of gipsies working at the castle
23 | The Slovaks, men who move heavy boxes at the castle
24 | Lucy Westenra, a woman who receives marriage proposals and walks in her sleep
26, 32 | Dr. John Seward, a doctor who runs a lunatic asylum
27 | Arthur Holmwood, the fiancé of Lucy
28 | Quincey P. Morris, an American who proposes to Lucy
29, 33 | R. M. Renfield, a patient who eats living creatures
31 | Mr. Swales, an old man who tells legends and lies
34 | Mrs. Westenra, Lucy's mother
4 | Bistritz, a post town in Transylvania
5 | Borgo Pass, a mountain pass leading toward the castle
6 | Bukovina, a place where the coach travels
7 | Castle Dracula, the location where Harker is imprisoned
8 | Golden Krone Hotel, the hotel where Harker stays in Bistritz
9 | Mittel Land, green sloping land with forests and hills
13 | Transylvania, the region where the castle is located
14 | London, the city to which the Count intends to go
15 | Purfleet, the location of the estate to be purchased
16 | Carfax, the name of the estate in Purfleet
17 | Exeter, the place where Peter Hawkins is located
18 | Whitby, a town where Mina and Lucy stay
30 | Chatham Street, the location from which Lucy writes her letter
35 | Kettleness, a headland near the sea''';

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
            'Here come $names ${List.filled(36, 'word').join(' ')} end.',
        ],
    ]
    ..reply = ((request) => switch (request.instruction) {
      SummaryInstructions.storySoFar => recapDraculaStory,
      final it when it == SummaryInstructions.character('Renfield') =>
        recapDraculaRenfield,
      _ => 'No picture shows this one.',
    })
    ..replyNames = ((request) => request.instruction == NameInstructions.join
        ? _recapDraculaJoined
        : _recapDraculaFound[_recapDraculaNames.indexWhere(
            request.text.contains,
          )]);
  useDraculaPlayer();
  playerScenario
    ..chapterCount = recapDraculaTitles.length
    ..chapterTitles = recapDraculaTitles;
  await testLibrary.ready;
  await seedAiServer(
    world.secure,
    address: 'https://ai.home.arpa/v1',
    token: null,
    model: recapDraculaModel,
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
  await world.play(recapDraculaTitles.length.toDouble());
  await openPlayerWithText(tester);
  await openRecapTab(tester);
  return world;
}

/// A linked text for the book [title] of the test library (its row in
/// `companion_texts`), so that its card in the library shows the text symbol.
Future<void> linkTextTo(String title, {String? id}) async {
  await testLibrary.db.customStatement(
    'INSERT INTO companion_texts '
    '(id, book_id, format, title, source_kind, size, sha256, '
    'converted_version, imported_at) '
    "VALUES (?, ?, 'txt', ?, 'device', 1, 'x', 1, 0)",
    [id ?? 'text-of-$title', testLibrary.bookIds[title], title],
  );
}
