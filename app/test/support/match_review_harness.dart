// The Review chapter matches screen and the card behind it, over a
// [FakeReviewPort] (task 3.9): a router with the book route (the Companion
// text card) and its chapter-matches child. The card's summary is the one the
// fake rows give, read again after every edit (the screen invalidates it).
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/book_detail/library_book_route.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/features/companion_text/review/chapter_matches_route.dart';
import 'package:golpo/features/companion_text/review/chapter_matches_screen.dart';
import 'package:golpo/features/companion_text/review/review_port.dart';
import 'package:golpo/features/companion_text/shift/shift_suggestion.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:material_ui/material_ui.dart';

import '../features/companion_text/fake_card_port.dart';
import 'fake_chapter_review_port.dart';
import 'fake_shift_port.dart';

const reviewBookId = 'b1';

const reviewLinkedText = LinkedTextView(
  title: 'Test Book',
  formatLabel: 'EPUB',
  sourceLabel: 'Project Gutenberg',
  sizeLabel: '1.1 MB',
);

/// What a scenario or test pumped.
class ReviewRig {
  ReviewRig(this.port, this.router, this.said);

  final FakeReviewPort port;
  final GoRouter router;

  /// The polite announcements the platform received.
  final List<String> said;
}

/// Pumps the card page; [openScreen] goes on to the screen at once (as the
/// card's action does). [shift] suggests a correction (default: none).
/// Announcements are recorded.
Future<ReviewRig> pumpReview(
  WidgetTester tester,
  FakeReviewPort port, {
  bool openScreen = true,
  ShiftSuggestionPort? shift,
  bool dark = true,
  double textScale = 1,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final said = <String>[];
  tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
    SystemChannels.accessibility,
    (message) async {
      if (message is Map && message['type'] == 'announce') {
        said.add((message['data'] as Map)['message'] as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger
        .setMockDecodedMessageHandler<dynamic>(
          SystemChannels.accessibility,
          null,
        ),
  );
  final router = GoRouter(
    initialLocation: libraryBookLocation(reviewBookId),
    routes: [
      GoRoute(
        path: '/library/book/:id',
        builder: (context, state) => const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: CompanionTextCard(bookId: reviewBookId),
          ),
        ),
        routes: [
          GoRoute(
            path: chapterMatchesRoutePath,
            builder: (context, state) =>
                ChapterMatchesScreen(bookId: state.pathParameters['id']!),
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        companionTextCardPortProvider.overrideWithValue(
          FakeCardPort(const CardLinked(reviewLinkedText)),
        ),
        companionTextReadProvider.overrideWithValue(null),
        chapterMatchReviewPortProvider.overrideWithValue(port),
        shiftSuggestionPortProvider.overrideWithValue(
          shift ?? FakeShiftPort(port),
        ),
        chapterMatchSummaryProvider.overrideWith(
          (ref, bookId) =>
              Stream.value(ChapterMatchSummary.fromSnapshot(port.snapshot)),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
        debugShowCheckedModeBanner: false,
        builder: (context, page) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: page!,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  if (openScreen) {
    unawaited(router.push(chapterMatchesLocation(reviewBookId)));
    await tester.pumpAndSettle();
  }
  return ReviewRig(port, router, said);
}

/// A port of [audio] audio chapters named "Chapter n" and [text] text
/// chapters named "Text chapter n".
FakeReviewPort reviewPort({
  int audio = 24,
  int? text,
  Set<int> uncertain = const {},
  Set<int> manual = const {},
  Set<int> none = const {},
  List<String>? audioTitles,
  String textPrefix = 'Text chapter',
}) {
  final textCount = text ?? audio;
  return FakeReviewPort(
    rows: reviewRows(
      audio,
      textCount: textCount,
      uncertain: uncertain,
      manual: manual,
      none: none,
    ),
    meta: reviewMeta(
      audioTitles: audioTitles ?? numberedTitles(audio),
      textTitles: numberedTitles(textCount, textPrefix),
    ),
  );
}
