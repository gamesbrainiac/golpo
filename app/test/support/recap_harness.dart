/// TEST ONLY: the Recap tab in the real player: a book of six chapters of ten
/// minutes with a text in memory, the real summary service, store and listening
/// history over the test library, and an AI server that is only an object.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show Key;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_providers.dart';
import 'package:golpo/features/player/recap/recap_reading.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/features/settings/ai_server/ai_server_connection.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo/platform/read_aloud/channel_system_voice.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart' show FakeSystemVoice;
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart' show Text;

import 'ai_server_harness.dart';
import 'library_harness.dart';
import 'player_text_harness.dart';
import 'player_ui_harness.dart';
import 'shell_harness.dart';

typedef AskedOf = ({String instruction, String text});

/// Where a request with text went, and the key that went with it.
typedef SentTo = ({String origin, String? authorization});

const recapChapterMs = 600000;
const recapTextId = 'recap-text';
const recapChapterTitles = [
  'The Old Sea-dog',
  'Black Dog Appears and Disappears',
  'The Black Spot',
  'The Sea-chest',
  'The Last of the Blind Man',
  'The Captain’s Papers',
];

const recapStoryText =
    'Jim Hawkins finds a treasure map in the sea chest of Billy Bones, a guest '
    'who died at the inn of his parents. Squire Trelawney buys a ship, the '
    'Hispaniola, and Dr Livesey comes along. The cook of the ship, Long John '
    'Silver, helps to choose the crew.\n\n'
    'Hidden in an apple barrel, Jim hears Silver plan a mutiny. On the island '
    'he slips away and meets Ben Gunn, who was left there three years ago.\n\n'
    'Meanwhile the doctor, the squire and Captain Smollett leave the ship with '
    'a few loyal men and make for a stockade.';

/// The scenario of the running test.
RecapWorld get recapWorld {
  if (_world == null) {
    final world = _world = RecapWorld._();
    addTearDown(() {
      _world = null;
      unawaited(world.textIds.close());
    });
  }
  return _world!;
}

RecapWorld? _world;

final class RecapWorld implements AiServerConnection {
  RecapWorld._();

  final secure = InMemorySecureKeyValueStore();
  final network = FakeLocalNetwork();
  final voice = FakeSystemVoice();

  /// What was sent to the server for summaries.
  final List<AskedOf> asked = [];

  /// What was sent to it for the names of a chapter, and to join them.
  final List<AskedOf> askedNames = [];

  /// Where each of both went, in order.
  final List<SentTo> sentTo = [];

  /// The origins at which nothing answers.
  final Set<String> down = {};

  /// The answer to one of those. Unless a test says otherwise there are no
  /// names in the book.
  FutureOr<String> Function(AskedOf request) replyNames = (_) => '-';

  /// The answer to a request; it may throw or take its time.
  FutureOr<String> Function(AskedOf request) reply = (request) =>
      request.instruction == SummaryInstructions.storySoFar
      ? recapStoryText
      : 'What happens in ${request.text.split(' ').first}.';

  /// What the server says it read.
  int? readTokens;

  /// The text of the book: `c2p5` begins paragraph 5 of chapter 2.
  List<List<String>> chapters = [
    for (var c = 1; c <= 6; c++)
      [
        for (var p = 1; p <= 20; p++)
          'c${c}p$p ${List.filled(48, 'word').join(' ')} end.',
      ],
  ];

  /// How the audio chapters are matched to the text.
  bool isMatchUncertain = false;

  /// Fails every look at what was heard.
  Object? unreadable;

  /// Holds every look at what was heard until it is completed.
  Completer<void>? hold;

  /// The id of the text now; null when there is none.
  String? textId = recapTextId;
  final textIds = StreamController<String?>.broadcast();

  late String bookId;

  /// What a test adds to [overrides].
  final List<Override> moreOverrides = [];

  List<Override> get overrides => [
    aiServerSecureStoreProvider.overrideWithValue(secure),
    localNetworkAccessProvider.overrideWithValue(network),
    aiServerResolverProvider.overrideWithValue(FakeNames({})),
    aiServerConnectorProvider.overrideWithValue(
      (address, token) => _At(this, address, token),
    ),
    heardTextProvider.overrideWith((ref) async => _heard),
    recapTextIdProvider.overrideWith((ref, _) async* {
      yield textId;
      yield* textIds.stream;
    }),
    systemVoiceProvider.overrideWithValue(voice),
    recapLanguageProvider.overrideWithValue((_) async => 'en-GB'),
    ...playerTextOverrides().cast<Override>(),
    ...moreOverrides,
  ];

  @override
  Future<List<String>> models({CancelToken? cancel}) async => ['gemma4:12b'];

  @override
  SummaryModel model(
    String name, {
    required AiServerConsent consent,
    required int contextTokens,
  }) => _Model(this, name, contextTokens, null);

  Future<HeardText?> _heard(String bookId) async {
    if (unreadable case final error?) throw error;
    await hold?.future;
    final id = textId;
    if (id == null) return null;
    final text = [
      for (final (i, paragraphs) in chapters.indexed)
        TextChapter(
          id: 'c$i',
          title: 'Text ${i + 1}',
          blocks: [
            for (final p in paragraphs) ParagraphBlock([TextRun(p)]),
          ],
        ),
    ];
    final index = buildWordIndex(
      TextDocument(converterVersion: 1, chapters: text),
    );
    const origin = AudioChapterOrigin.metadata;
    return HeardText(
      textId: id,
      index: index,
      loadChapter: (i) async => text[i],
      plan: await planHeardText(
        played: await testLibrary.progress.playedSpans(bookId),
        audio: AudioChapterList.ready(
          origin: origin,
          titlesSynthetic: false,
          chapters: [
            for (var i = 0; i < text.length; i++)
              AudioChapter(
                index: i,
                title: '$i',
                start: Duration(milliseconds: i * recapChapterMs),
                end: Duration(milliseconds: (i + 1) * recapChapterMs),
              ),
          ],
        ),
        matches: [
          for (var i = 0; i < text.length; i++)
            MatchRow(
              audio: i,
              text: i,
              confidence: 1,
              uncertain: isMatchUncertain,
              manual: false,
            ),
        ],
        index: index,
        estimate: (_, durationMs, textChapter) async => buildChapterEstimate(
          index: index,
          origin: origin,
          durationMs: durationMs,
          textChapter: textChapter,
          wholeBook: false,
          points: const [],
        ),
      ),
    );
  }

  /// Everything up to [chapters] chapters was played, and the book is there.
  Future<void> play(double chapters) async {
    final ms = (chapters * recapChapterMs).round();
    await testLibrary.progress.setPosition(
      bookId,
      ms,
      played: [PlayedSpan(0, ms)],
    );
    await testLibrary.progress.flush();
  }

  /// The user takes the text away.
  Future<void> removeText() async {
    textId = null;
    await testLibrary.db.customStatement('DELETE FROM companion_texts');
    textIds.add(null);
  }

  SummaryStore get store => SummaryStore(testLibrary.db);
}

/// The server at one address.
final class _At implements AiServerConnection {
  const _At(this._world, this._address, this._token);

  final RecapWorld _world;
  final AiServerAddress _address;
  final AiServerToken? _token;

  @override
  Future<List<String>> models({CancelToken? cancel}) =>
      _world.models(cancel: cancel);

  @override
  SummaryModel model(
    String name, {
    required AiServerConsent consent,
    required int contextTokens,
  }) {
    // As the real client, which refuses it with every request.
    if (!consent.covers(_address)) {
      throw const AiServerException(AiServerFailure.noConsent);
    }
    return _Model(_world, name, contextTokens, (
      origin: _address.origin,
      authorization: _token?.headerFor(_address),
    ));
  }
}

final class _Model implements SummaryModel {
  const _Model(this._world, this.name, this.contextTokens, this._at);

  final RecapWorld _world;
  final SentTo? _at;

  @override
  final String name;

  @override
  final int contextTokens;

  @override
  Future<SummaryAnswer> answer({
    required String instruction,
    required String text,
    CancelToken? cancel,
  }) async {
    final request = (instruction: instruction, text: text);
    final isNames =
        instruction == NameInstructions.chapter ||
        instruction == NameInstructions.join;
    (isNames ? _world.askedNames : _world.asked).add(request);
    if (_at case final at?) {
      _world.sentTo.add(at);
      if (_world.down.contains(at.origin)) {
        throw const AiServerException(AiServerFailure.cannotConnect);
      }
    }
    final stopped = Completer<String>();
    cancel?.onCancel(() {
      if (!stopped.isCompleted) {
        stopped.completeError(
          const AiServerException(AiServerFailure.cancelled),
        );
      }
    });
    unawaited(stopped.future.then<void>((_) {}, onError: (_) {}));
    final answer = await Future.any([
      Future(() => (isNames ? _world.replyNames : _world.reply)(request)),
      stopped.future,
    ]);
    return SummaryAnswer(answer, readTokens: _world.readTokens);
  }
}

/// Starts the app with a server set up ([server], [consent]) and opens the
/// player on Cover, with the first [heard] chapters played.
Future<RecapWorld> openRecapPlayer(
  WidgetTester tester, {
  double heard = 2.5,
  bool server = true,
  bool consent = true,
  bool text = true,
  String address = homeAddress,
}) async {
  final world = recapWorld;
  if (!text) {
    world.textId = null;
    playerTextScenario.linked = false;
  }
  playerScenario
    ..title = 'Treasure Island'
    ..author = 'Robert Louis Stevenson'
    ..chapterCount = 6
    ..chapterTitles = recapChapterTitles;
  await testLibrary.ready;
  if (server) {
    await seedAiServer(world.secure, address: address, consent: consent);
    await AiServerRecord(DriftSettingsStore(testLibrary.db)).markKept();
  }
  await pumpGolpoApp(tester, overrides: world.overrides);
  await ensureBookLoaded(tester);
  world.bookId = appEngine(tester).state.bookId!;
  await appEngine(tester).pause();
  if (text) {
    await testLibrary.db.customStatement(
      'INSERT INTO companion_texts '
      '(id, book_id, format, title, source_kind, size, sha256, '
      'converted_version, imported_at) '
      "VALUES (?, ?, 'txt', 'Treasure Island', 'device', 1, 'x', 1, 0)",
      [recapTextId, world.bookId],
    );
  }
  if (heard > 0) await world.play(heard);
  await openPlayerWithText(tester);
  return world;
}

/// Saves the source [id] beside the one of [openRecapPlayer], not in use, and
/// lets the app see it.
Future<void> addRecapSource(
  WidgetTester tester,
  String id, {
  String address = 'https://192.168.1.77:11434/v1',
  String token = 'other-key-4712', // gitleaks:allow
  String model = 'qwen3.5:4b',
  bool consent = true,
  bool isPreparing = false,
}) async {
  final app = appContainer(tester);
  // The first one is moved before anything is added.
  await app.read(aiServerProvider.future);
  await seedAiSource(
    recapWorld.secure,
    DriftSettingsStore(testLibrary.db),
    id,
    address: address,
    token: token,
    model: model,
    consent: consent,
    isPreparing: isPreparing,
  );
  app.invalidate(aiServerProvider);
  await app.read(aiServerProvider.future);
  await settleRecap(tester);
}

/// Lets what is under way come to rest; `pumpAndSettle` would wait for a
/// progress bar for ever.
Future<void> settleRecap(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 25));
  }
}

Future<void> openRecapTab(WidgetTester tester) =>
    tapRecap(tester, playerTabRecapKey);

Future<void> tapRecap(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key, skipOffstage: false));
  await tester.pump();
  await tester.tap(find.byKey(key));
  await settleRecap(tester);
}

/// The words of the widget with [key] on screen; null when it is not there.
String? recapWords(WidgetTester tester, Key key) {
  final found = find.byKey(key);
  return found.evaluate().isEmpty ? null : tester.widget<Text>(found).data;
}

/// Gives the book people and places, and a model that finds them: Jim and the
/// inn from the first chapter on, the others later.
void giveRecapNames() {
  final chapters = recapWorld.chapters;
  void say(int chapter, int paragraph, String text) =>
      chapters[chapter][paragraph] =
          'c${chapter + 1}p${paragraph + 1} $text '
          '${List.filled(30, 'word').join(' ')} end.';
  for (final c in [0, 1, 2]) {
    say(c, 3, 'Here Jim Hawkins stood in the Admiral Benbow again.');
  }
  say(0, 4, 'Then Billy Bones and Dr Livesey met Black Dog near Bristol.');
  say(1, 4, 'Then Billy Bones and Dr Livesey spoke of Captain Flint.');
  say(1, 5, 'Once Mrs Hawkins and Squire Trelawney came by.');
  const people = {
    'Jim Hawkins': 'the boy who tells the story',
    'Billy Bones': 'an old sailor who hides at the inn and fears a visitor',
    'Dr Livesey': 'the doctor and magistrate of the village',
    'Black Dog': 'a pale man with two fingers missing',
    'Captain Flint': 'a dead pirate whose treasure is wanted',
    'Mrs Hawkins': 'the mother of Jim',
    'Squire Trelawney': 'a rich landowner who talks too much',
  };
  const places = {
    'Admiral Benbow': 'the inn of the Hawkins family by the sea',
    'Bristol': 'a port',
  };
  recapWorld.replyNames = (request) {
    final lines = [
      // Nothing to join: every entry keeps its line.
      if (request.instruction == NameInstructions.join)
        for (final line in request.text.split('\n'))
          if (line.split(' | ') case [final number, _, final name, ...])
            '$number | ${{...people, ...places}[name] ?? 'somebody'}'
          else
            ''
      else ...[
        for (final MapEntry(key: name, value: line) in people.entries)
          if (request.text.contains(name)) 'PERSON | $name | $line',
        for (final MapEntry(key: name, value: line) in places.entries)
          if (request.text.contains(name)) 'PLACE | $name | $line',
      ],
    ];
    return lines.isEmpty ? '-' : lines.join('\n');
  };
}

/// Types [name] and asks about it with the button [key].
Future<void> askRecapName(
  WidgetTester tester,
  String name, [
  Key key = recapPersonKey,
]) async {
  if (find.byKey(recapNameKey, skipOffstage: false).evaluate().isEmpty) {
    await tapRecap(tester, recapSomeoneMissingKey);
  }
  await tester.ensureVisible(find.byKey(recapNameKey, skipOffstage: false));
  await tester.enterText(find.byKey(recapNameKey), name);
  await tester.pump();
  await tapRecap(tester, key);
}
