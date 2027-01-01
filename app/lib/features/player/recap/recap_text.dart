/// Every word of the Recap tab (add-book-summaries design D9, D13, D14 and
/// D16).
library;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:golpo/features/player/recap/recap_jobs.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo_core/golpo_core.dart';

const recapStoryTitle = 'Story so far';
const recapStoryNone =
    'A summary of everything you have heard in this book, and of nothing that '
    'comes after.';
const recapWrite = 'Write the summary';
const recapReadAll = 'Read all';
const recapReadAloud = 'Read aloud';
const recapReadAloudStop = 'Stop reading';
const recapUpdate = 'Bring up to date';
const recapAgain = 'Make it again';
const recapBack = 'Back to the recap';

const recapNamesTitle = 'People and places';
const recapNamesNone =
    'Golpo lists them here by itself, each with a line that says who or what it '
    'is, when it writes the story so far.';
const recapNamesMissing =
    'Golpo has not looked for people and places in all the chapters yet.';
const recapNamesNotJoined = 'The same person or place may be listed twice.';
const recapNamesEmpty =
    'No names of people or places were found in what you have heard.';
const recapNamesTooShort =
    'You have not heard enough yet for Golpo to find people and places.';
const recapFindNames = 'Find people and places';
const recapUpdateNames = 'Update the list';
const recapFewerNames = 'Show fewer';
String recapAllNames(int count) => 'Show all $count';
const recapAskedBefore = 'You also asked about';
const recapSomeoneMissing = 'Someone missing?';
const recapNameField = 'Name of a person or place';
const recapAskPerson = 'About a person';
const recapAskPlace = 'About a place';

const recapChaptersTitle = 'Chapters';
const recapChapterPart = 'As far as you have heard';
const recapChapterWritten = 'Summary written';
const recapChapterNone = 'No summary yet';
const recapChapterRunning = 'Being summarised';
const recapChapterEnded = 'No summary: see why';

/// The label that every summary carries (D9). [place] is the title of the
/// chapter it reaches.
String recapLabel(
  BookSummary summary,
  String place, {
  required bool isEarlier,
}) =>
    'Written by an AI (${summary.model}) and can be wrong. '
    'Covers what you had heard up to "$place".'
    '${isEarlier ? ' You have heard more since then.' : ''}';

/// The same under the list of people and places, or null while there is none.
String? recapNamesLabel(
  BookNames names,
  String Function(SummaryPlace) title,
) => switch (names) {
  BookNames(:final model?, :final reaches?) when names.entries.isNotEmpty =>
    'This list was made by an AI ($model) and can be wrong or miss someone. '
        'Covers what you had heard up to "${title(reaches)}".',
  _ => null,
};

/// What a screen reader says for a name asked before.
String recapNameLabel(SummarySubject subject) =>
    recapHeardNameLabel(subject.kind, subject.name!, const []);

/// What a screen reader says for a person or place in the list.
String recapHeardNameLabel(
  SummaryKind kind,
  String name,
  List<String> details,
) => [
  name,
  kind == SummaryKind.place ? 'place' : 'person',
  ...details,
].join(', ');

// ----------------------------------------------------------------- progress

const recapRunningHint =
    'This can take a few minutes. It goes on when you leave this page or the '
    'player.';
const recapStop = 'Stop';
const recapNamesWaiting = 'The people and places come after the summary.';

/// How far a request is, in words. Without a [subject] it is the one for the
/// people and places.
String recapProgressText(SummarySubject? subject, SummaryProgress? progress) {
  if (subject == null) {
    return switch (progress) {
      null => 'Looking for people and places',
      SummaryProgress(:final done, :final total, textChapter: _?) =>
        'Looking for people and places: chapter ${done + 1} of ${total - 1}',
      _ => 'Putting the people and places together',
    };
  }
  if (progress == null) return 'Getting ready';
  final SummaryProgress(:done, :total, :textChapter) = progress;
  return switch (subject.kind) {
    SummaryKind.storySoFar when textChapter != null =>
      'Summarising the chapters first: ${done + 1} of ${total - 1}',
    SummaryKind.storySoFar => 'Putting the story together',
    SummaryKind.chapter when total > 1 && done < total - 1 =>
      'Reading the chapter: part ${done + 1} of ${total - 1}',
    SummaryKind.chapter when total > 1 => 'Putting the parts together',
    SummaryKind.chapter => 'Reading the chapter',
    _ => 'Looking through what you have heard',
  };
}

// ------------------------------------------------------------ heard before

/// The question of D16; [chapter] is null for a book that is one long file.
String recapHeardQuestion(String? chapter) => chapter == null
    ? 'Have you heard everything up to your place in the book?'
    : 'Have you heard everything up to "$chapter"?';
const recapHeardWhy =
    'You are further in this book than Golpo has seen you listen. A summary '
    'tells only what you have heard, so that it gives nothing away.';
const recapHeardAnswers =
    'With "No", only what you play in Golpo counts. Golpo asks this once for '
    'each book.';
const recapHeardYes = 'Yes, I have';
const recapHeardNo = 'No';
const recapHeardFailed = 'Your answer could not be saved. Try again.';

// -------------------------------------------------------------- read aloud

/// Why a summary in [language] is not read aloud.
String recapVoiceText(ReadAloudProblem problem, String? language) =>
    switch (problem) {
      ReadAloudProblem.noVoice =>
        'This device has no voice for the language of this summary'
            '${language == null ? '' : ' ("$language")'} that works without '
            'the internet. You can add one in the settings of the device, '
            'where the voices for reading text aloud are.',
      ReadAloudProblem.noSound =>
        'Golpo cannot use the sound of this device right now, for example '
            'because of a call. Try again later.',
      ReadAloudProblem.failed =>
        'The voice of this device did not work. Try again.',
    };

// ---------------------------------------------------------------- messages

const recapUnreadable =
    'Golpo could not read what you have heard of this book.';

/// What the user can do about a message.
enum RecapStep {
  tryAgain('Try again'),
  bookDetails('Open the book'),
  chapterMatches('Check the chapters'),
  aiSettings('Open $aiServerTitle'),
  systemSettings('Open system settings');

  const RecapStep(this.label);

  final String label;
}

/// A message with the next steps, the most useful one first.
typedef RecapMessage = ({String text, List<RecapStep> steps});

/// Why the tab has nothing to show, or why there is no summary.
RecapMessage recapUnavailable(
  SummaryUnavailable why, {
  required bool hasText,
}) => switch (why) {
  SummaryNeedsText() when !hasText => (
    text:
        'Summaries are made from the text of the book, and this book has none '
        'yet. Open the book and add a companion text.',
    steps: const [RecapStep.bookDetails],
  ),
  SummaryNeedsText() || SummaryTextUnreadable() => (
    text:
        'Golpo cannot read the text of this book right now. Try again, or open '
        'the book and look at its companion text.',
    steps: const [RecapStep.tryAgain, RecapStep.bookDetails],
  ),
  SummaryAsksHeardBefore() => (
    text: 'Golpo needs to know first how much of this book you have heard.',
    steps: const [RecapStep.tryAgain],
  ),
  SummaryNothingHeard(:final leftOut) when leftOut.isEmpty => (
    text:
        'There is nothing to sum up yet. Listen for a few minutes, then come '
        'back.',
    steps: const [RecapStep.tryAgain],
  ),
  SummaryNothingHeard(:final leftOut) when recapDoubtful(leftOut) > 0 => (
    text:
        'Golpo is not sure which chapters of the text belong to what you have '
        'heard. Check them, then come back.',
    steps: const [RecapStep.chapterMatches],
  ),
  SummaryNothingHeard() => (
    text:
        'Golpo cannot tell yet which part of the text you have heard. Listen '
        'to the end of a chapter, then come back.',
    steps: const [RecapStep.tryAgain],
  ),
};

/// How many of the chapters in [leftOut] the user can put right.
int recapDoubtful(Map<int, LeftOutReason> leftOut) => leftOut.values
    .where(
      (why) => switch (why) {
        LeftOutReason.uncertainMatch ||
        LeftOutReason.shiftSuspected ||
        LeftOutReason.doesNotFit => true,
        LeftOutReason.noText ||
        LeftOutReason.sharedText ||
        LeftOutReason.noEstimate => false,
      },
    )
    .length;

/// Under the chapters, when [count] of them are missing for that reason.
String recapLeftOut(int count) =>
    '${count == 1 ? 'One chapter you played is' : '$count chapters you played are'} '
    'missing here, because Golpo is not sure which part of the text belongs to '
    '${count == 1 ? 'it' : 'them'}.';

/// Why people and places are missing, and what to do. Those that were found are
/// in the list.
RecapMessage recapNamesEndedMessage(RecapEnded ended, {required bool hasText}) {
  final (:text, :steps) = _namesEnded(ended, hasText: hasText);
  return (
    text: switch (ended.why) {
      SummaryStopped() || SummaryNeedsConsent() => text,
      _ =>
        'Golpo could not look for people and places in all the chapters. '
            '$text',
    },
    steps: steps,
  );
}

RecapMessage _namesEnded(
  RecapEnded ended, {
  required bool hasText,
}) => switch (ended.why) {
  SummaryTextCutOff() => (
    text: switch (ended.company) {
      final AiCompany company =>
        '${company.name} did not take the whole text. Choose another model, '
            'and choose the size it really has under '
            '"$aiServerContextLabel" in the settings.',
      null =>
        'The server did not read the whole text. Raise the context size on '
            'the server, and choose the size it really has under '
            '"$aiServerContextLabel" in the settings.',
    },
    steps: const [RecapStep.aiSettings, RecapStep.tryAgain],
  ),
  // The server works, or there would be no story: it is the model.
  SummaryServerFailed(failure: AiServerFailure.invalidAnswer) => (
    text:
        'The AI answered with something Golpo does not understand. Try again. '
        'If that happens often, choose another model in the settings.',
    steps: const [RecapStep.tryAgain, RecapStep.aiSettings],
  ),
  SummaryStorageFailed() => (
    text:
        'They could not be saved. Check that this device has free space, '
        'then try again.',
    steps: const [RecapStep.tryAgain],
  ),
  SummaryFailed() => (
    text: 'Something went wrong.',
    steps: const [RecapStep.tryAgain],
  ),
  SummaryStopped() => (
    text: 'Stopped. The names that were found are kept.',
    steps: const [RecapStep.tryAgain],
  ),
  _ => recapEndedMessage(_story, ended, hasText: hasText),
};

const _story = SummarySubject.storySoFar();

/// Why [subject] has no summary, and what to do.
RecapMessage recapEndedMessage(
  SummarySubject subject,
  RecapEnded ended, {
  required bool hasText,
}) => switch (ended.why) {
  final SummaryUnavailable why => recapUnavailable(why, hasText: hasText),
  SummaryNameNotHeard() => (
    text:
        '"${subject.name}" does not occur in what you have heard so far. '
        'Nothing was sent. Check the spelling, or ask again later.',
    steps: const [],
  ),
  SummaryTooLittleHeard() => (
    text:
        'You have not heard enough yet for a story so far. Nothing was sent. '
        'Listen for a few more minutes, then try again.',
    steps: const [RecapStep.tryAgain],
  ),
  SummaryNeedsConsent() => (
    text:
        'Nothing was sent, because you have not agreed to it. Golpo asks again '
        'when you try again.',
    steps: const [RecapStep.tryAgain],
  ),
  SummaryTextCutOff() => (
    text: switch (ended.company) {
      final AiCompany company =>
        '${company.name} did not take the whole text, so this summary would '
            'miss something. Choose another model, and choose the size it '
            'really has under "$aiServerContextLabel" in the settings.',
      null =>
        'The server did not read the whole text, so this summary would miss '
            'something. Raise the context size on the server, and choose the '
            'size it really has under "$aiServerContextLabel" in the '
            'settings.',
    },
    steps: const [RecapStep.aiSettings, RecapStep.tryAgain],
  ),
  SummaryStorageFailed() => (
    text:
        'The summary could not be saved. Check that this device has free '
        'space, then try again.',
    steps: const [RecapStep.tryAgain],
  ),
  SummaryFailed() => (
    text: 'Something went wrong while the summary was being made.',
    steps: const [RecapStep.tryAgain],
  ),
  SummaryStopped() => (
    text: 'Stopped. Chapters that were finished are kept.',
    steps: const [RecapStep.tryAgain],
  ),
  // The address was fine when it was tested: it is the model that is gone.
  SummaryServerFailed(failure: AiServerFailure.refused, statusCode: 404) => (
    text:
        'The server does not know the model you chose. Choose one again in the '
        'settings.',
    steps: const [RecapStep.aiSettings, RecapStep.tryAgain],
  ),
  SummaryServerFailed(:final failure, :final statusCode) => _server(
    AiServerException(failure, statusCode: statusCode),
    ended,
  ),
  final Object error => _server(error, ended),
};

RecapMessage _server(Object error, RecapEnded ended) {
  final text = aiServerErrorText(error, company: ended.company);
  final isRefused =
      error is AiServerException &&
      error.failure == AiServerFailure.localNetworkRefused;
  return (
    text: ended.mayHideRefusal
        ? '$text ${aiLocalNetworkMaybe(defaultTargetPlatform)}'
        : text,
    steps: [
      if (isRefused) RecapStep.systemSettings,
      RecapStep.tryAgain,
      if (ended.mayHideRefusal && !isRefused) RecapStep.systemSettings,
      if (error is AiServerException && !isRefused) RecapStep.aiSettings,
    ],
  );
}
