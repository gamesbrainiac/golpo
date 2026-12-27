/// What the Companion text card shows and the port behind it (task TXT-114 of
/// add-companion-texts). The card is a pure view of [CompanionCardState];
/// [CompanionTextCardPort] is the one app-facing interface to the service.
library;

import 'package:golpo_core/golpo_core.dart';

/// The words of the card.
abstract final class CompanionCardText {
  static const heading = 'Companion text';
  static const unlinkedExplanation =
      'Read along with this audiobook. Add an EPUB, MOBI or TXT file from '
      'this device, or find a text through a plugin.';
  static const findText = 'Find a text';
  static const addFile = 'Add a file';
  static const read = 'Read';
  static const reviewMatches = 'Review chapter matches';
  static const change = 'Change';
  static const unlink = 'Unlink';
  static const cancel = 'Cancel';
  static const dismiss = 'Dismiss';
  static const keepFile = 'Keep file';
  static const deleteFile = 'Delete file';
  static const converting = 'Preparing the text';
  static const downloading = 'Downloading the text';
  static const retry = 'Retry';
  static const downloadNowOnCellular = 'Download now on cellular';
  static const sourceGone =
      'This text is no longer offered by its source. Add the file again '
      'instead.';
  static const textDownloadFailed = 'The text could not be downloaded.';
  static const waitingForNetwork = 'Waiting for network';
  static const fileMissing = 'Text file missing';
  static const notAvailable = 'This is not available yet.';
  static const actionFailed = 'That did not work. Try again.';
  static const unlinkedKept = 'Text unlinked. The file is kept on this device.';
  static const unlinkedDeleted = 'Text unlinked and its file deleted.';
  static const downloadingAgain = 'Downloading the text';
  static const cancelConverting = 'Cancel preparing the text';
  static const cancelDownload = 'Cancel the text download';
  static const cellularSpoken = 'Download now on cellular, the text download';
  static const dismissSpoken = 'Dismiss the message about the text';
  static const offlineAction =
      'You are offline. Try again when you are back online.';

  /// "Text linked to Dracula": the outcome of a link, naming the audiobook.
  static String linkedTo(String book) => 'Text linked to $book';

  /// "Could not link: " and the reason.
  static String couldNotLink(String reason) => 'Could not link: $reason';

  static const sourceDevice = 'Added from this device';

  /// Appended to the match summary when matching used order only.
  static const matchedByOrder = ' (matched by order)';

  /// The note when the audiobook is one file without chapters.
  static const noChapters = 'This audiobook has no chapters';

  /// The label of the opt-in whole-book estimate switch.
  static const wholeBookSwitch =
      'Estimate position over the whole book (rough)';

  /// Said after the switch changed.
  static const wholeBookOn = 'Whole-book estimate on';
  static const wholeBookOff = 'Whole-book estimate off';

  /// The notice when manual matches were dropped by a re-match.
  static const droppedOne = '1 manual match was dropped';
  static String droppedMany(int count) => '$count manual matches were dropped';

  /// The most characters of a title or source shown.
  static const maxShown = 200;

  /// "Read Dracula": the action's spoken name for [title].
  static String spoken(String action, String title) => '$action $title';

  /// Plain text cut to [maxShown] characters.
  static String clip(String text) {
    final t = text.trim();
    return t.length <= maxShown ? t : '${t.substring(0, maxShown)}…';
  }
}

/// A linked text as the card shows it.
final class LinkedTextView {
  /// A linked text.
  const LinkedTextView({
    required this.title,
    required this.formatLabel,
    required this.sourceLabel,
    required this.sizeLabel,
    this.matchSummary,
    this.matchNotes = const [],
    this.matchToCheck = 0,
    this.matchNeedsReview = false,
    this.noChapters = false,
  });

  /// The view of [link]; [pluginName] names its plugin source.
  factory LinkedTextView.fromLink(
    CompanionTextLink link, {
    String? pluginName,
    String? matchSummary,
  }) => LinkedTextView(
    title: link.title,
    formatLabel: link.format.wireName.toUpperCase(),
    sourceLabel: link.sourceKind == TextSourceKind.plugin
        ? (pluginName ?? 'A plugin')
        : CompanionCardText.sourceDevice,
    sizeLabel: formatStorageSize(link.size),
    matchSummary: matchSummary,
  );

  final String title;

  /// "EPUB".
  final String formatLabel;

  /// A plugin name or "Added from this device".
  final String sourceLabel;

  /// "1.1 MB".
  final String sizeLabel;

  /// "24 of 24 audio chapters matched", once matching has run.
  final String? matchSummary;

  /// Notes under the summary: "This audiobook has no chapters", the dropped
  /// manual matches notice.
  final List<String> matchNotes;

  /// Matches to check (the count the review action names).
  final int matchToCheck;

  /// Some chapter is unmatched or to check: the review action is emphasised.
  final bool matchNeedsReview;

  /// The audiobook is one file without chapters: the card offers the
  /// whole-book estimate switch.
  final bool noChapters;

  /// This view with [summary] (and its notes) in place of the match part.
  LinkedTextView withMatch(ChapterMatchSummary? summary) => summary == null
      ? this
      : LinkedTextView(
          title: title,
          formatLabel: formatLabel,
          sourceLabel: sourceLabel,
          sizeLabel: sizeLabel,
          matchSummary: summary.line,
          matchNotes: summary.notes,
          matchToCheck: summary.toCheck,
          matchNeedsReview: summary.needsReview,
          noChapters: summary.noChapters,
        );

  /// "Dracula, Project Gutenberg, 1.1 MB, 24 of 24 audio chapters matched".
  String get sentence {
    final head = [
      CompanionCardText.clip(title),
      CompanionCardText.clip(sourceLabel),
      sizeLabel,
      ?matchSummary,
    ].join(', ');
    return [head, ...matchNotes].join('. ');
  }
}

/// The match summary of a book's linked text, as the card shows it:
/// [line] is "N of M audio chapters matched[, K to check][ (matched by
/// order)]"; [notes] are further sentences (no chapters, dropped matches).
final class ChapterMatchSummary {
  const ChapterMatchSummary({
    required this.line,
    this.notes = const [],
    this.toCheck = 0,
    this.needsReview = false,
    this.noChapters = false,
  });

  /// Builds the summary of [snapshot]; [droppedCount] manual matches were
  /// dropped by the re-match that produced it (0: no notice).
  factory ChapterMatchSummary.fromSnapshot(
    MatchSnapshot snapshot, {
    int droppedCount = 0,
  }) {
    final summary = snapshot.summary;
    return ChapterMatchSummary(
      toCheck: summary.toCheck,
      noChapters: snapshot.noChapters,
      needsReview: summary.toCheck > 0 || summary.matched < summary.total,
      line: summary.orderOnly
          ? '${summary.text}${CompanionCardText.matchedByOrder}'
          : summary.text,
      notes: [
        if (snapshot.noChapters) CompanionCardText.noChapters,
        if (droppedCount == 1)
          CompanionCardText.droppedOne
        else if (droppedCount > 1)
          CompanionCardText.droppedMany(droppedCount),
      ],
    );
  }

  /// "24 of 24 audio chapters matched".
  final String line;

  /// Sentences after [line].
  final List<String> notes;

  /// Matches to check.
  final int toCheck;

  /// Some chapter is unmatched or to check.
  final bool needsReview;

  /// The audiobook is one file without chapters.
  final bool noChapters;
}

/// Why a link failed, as a class the card words in one plain sentence.
enum CardFailureKind {
  drm,
  unsupported,
  mobiUnsupported,
  tooLarge,
  noSpace,
  unsafe,
  notText,
  unreadable,
  damagedDownload,
}

/// A failed link.
final class CardFailure {
  /// A failure of [kind]; the byte amounts are for [CardFailureKind.noSpace].
  const CardFailure(this.kind, {this.neededBytes, this.availableBytes});

  /// The failure behind [outcome], or null when it is not one (success,
  /// cancelled).
  static CardFailure? fromOutcome(
    TextIngestOutcome outcome,
  ) => switch (outcome) {
    TextIngestRefused(:final reason) => CardFailure(switch (reason) {
      TextRefusal.drmProtected => CardFailureKind.drm,
      TextRefusal.unknown => CardFailureKind.unsupported,
      TextRefusal.tooLarge => CardFailureKind.tooLarge,
      TextRefusal.mobiUnsupported => CardFailureKind.mobiUnsupported,
      TextRefusal.unsafe || TextRefusal.archiveLimits => CardFailureKind.unsafe,
      TextRefusal.notReadableText => CardFailureKind.notText,
      _ => CardFailureKind.unreadable,
    }),
    TextIngestNoSpace(:final requiredBytes, :final freeBytes) => CardFailure(
      CardFailureKind.noSpace,
      neededBytes: requiredBytes,
      availableBytes: freeBytes,
    ),
    TextIngestFailed() => const CardFailure(CardFailureKind.unreadable),
    _ => null,
  };

  final CardFailureKind kind;
  final int? neededBytes;
  final int? availableBytes;

  /// One plain sentence; never a code.
  String get message => switch (kind) {
    CardFailureKind.drm =>
      'This book is protected by DRM and cannot be used in Golpo.',
    CardFailureKind.unsupported => 'Golpo can link EPUB, MOBI and TXT files',
    CardFailureKind.mobiUnsupported =>
      'This MOBI file uses an unsupported format',
    CardFailureKind.tooLarge =>
      'This file is too large to link (limit 104.9 MB).',
    CardFailureKind.noSpace => _noSpace(),
    CardFailureKind.unsafe => 'This file looks unsafe, so it was not added.',
    CardFailureKind.notText => 'This file does not look like readable text.',
    CardFailureKind.unreadable => 'This book could not be read.',
    CardFailureKind.damagedDownload => 'The download was damaged. Try again.',
  };

  String _noSpace() {
    final need = neededBytes;
    final have = availableBytes;
    if (need == null) return 'There is not enough space to add this text.';
    final needed = formatStorageSize(need);
    return have == null
        ? 'There is not enough space: $needed is needed.'
        : 'There is not enough space: $needed is needed and '
              '${formatStorageSize(have)} is available.';
  }
}

/// What the card shows.
sealed class CompanionCardState {
  const CompanionCardState();
}

/// No text is linked.
final class CardUnlinked extends CompanionCardState {
  const CardUnlinked();
}

/// A file is being copied and converted; [fraction] is null when unknown.
final class CardConverting extends CompanionCardState {
  const CardConverting({this.fraction});
  final double? fraction;
}

/// A text is downloading; [waiting] is true while the network is away.
/// From the download manager (task 1.19) it also names the manager's
/// [entryId], the words of the step ([statusText], e.g. "Waiting for
/// Wi-Fi") and whether "Download now on cellular" applies.
final class CardDownloading extends CompanionCardState {
  const CardDownloading({
    this.fraction,
    this.waiting = false,
    this.entryId,
    this.statusText,
    this.canUseCellular = false,
  });
  final double? fraction;
  final bool waiting;
  final String? entryId;
  final String? statusText;
  final bool canUseCellular;

  /// The line above the bar.
  String get label =>
      statusText ??
      (waiting
          ? CompanionCardText.waitingForNetwork
          : CompanionCardText.downloading);
}

/// A text download needs attention: [sentence] says why in plain words;
/// [canRetry] when trying again can work. Cancel always removes the entry.
final class CardDownloadFailed extends CompanionCardState {
  const CardDownloadFailed({
    required this.entryId,
    required this.sentence,
    required this.canRetry,
  });
  final String entryId;
  final String sentence;
  final bool canRetry;
}

/// A text is linked and its file is there.
final class CardLinked extends CompanionCardState {
  const CardLinked(this.text);
  final LinkedTextView text;
}

/// A text is linked but its file is gone (a restored backup);
/// [actionLabel] is the [MissingFileAction] label.
final class CardFileMissing extends CompanionCardState {
  const CardFileMissing(this.text, this.actionLabel);
  final LinkedTextView text;
  final String actionLabel;
}

/// The last link failed; [dismiss] goes back to what was there before.
final class CardError extends CompanionCardState {
  const CardError(this.failure);
  final CardFailure failure;
}

/// What an action ended with.
enum CardActionResult {
  /// It ran (or was started; progress arrives through the state).
  done,

  /// The user backed out; nothing to say.
  cancelled,

  /// Not wired yet.
  notAvailable,

  /// "Download again": the plugin or the text is no longer there.
  sourceGone,

  /// It failed in a way the state does not show.
  failed,
}

/// The app-facing interface of the card. The production implementation
/// calls `CompanionTextService`; tests use a fake.
abstract interface class CompanionTextCardPort {
  /// The card's state for [bookId], live; emits the current one first.
  Stream<CompanionCardState> watch(String bookId);

  /// Opens "Link a text" (task 1.17).
  Future<CardActionResult> findText(String bookId);

  /// Picks a file and links it (task 1.15).
  Future<CardActionResult> addFile(String bookId);

  /// Replaces the link: picks the new text and asks for the replace
  /// confirmation naming both texts (tasks 1.17, 1.21).
  Future<CardActionResult> change(String bookId);

  /// "Add the file again" or "Download again" for a missing file.
  Future<CardActionResult> fixMissingFile(String bookId);

  /// Unlinks with [choice].
  Future<CardActionResult> unlink(String bookId, UnlinkChoice choice);

  /// Cancels the running conversion or download.
  Future<void> cancel(String bookId);

  /// Leaves the error state for what was there before.
  Future<void> dismissError(String bookId);
}
