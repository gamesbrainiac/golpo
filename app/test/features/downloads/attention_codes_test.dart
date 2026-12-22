// Every needs-attention, waiting and hand-off code the core can put on a
// download has its own sentence in the app (task 3.37). The codes are taken
// from the core's own constants, so a new one fails here until it is named.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_fix_actions.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';

/// Every `state_reason` / `error_code` of a needs-attention entry.
final _attentionCodes = <String>{
  for (final k in TransferFailureKind.values) transferFailureCode(k),
  for (final r in RefreshAttention.values) r.code,
  DownloadManager.descriptorUnavailable,
  DownloadManager.descriptorMismatch,
  DownloadManager.handoffFailed,
  DownloadLimits.rejectionCode,
  VerifyingFileFinisher.mismatchCode,
  VerifyingFileFinisher.ioErrorCode,
  VerifyingFileFinisher.stoppedCode,
  VerifyingFileFinisher.decryptFailedCode,
  VerifyingFileFinisher.decryptIoErrorCode,
  VerifyingFileFinisher.decryptStoppedCode,
  verifyMismatchCode(1),
  handoffConflictCode,
  handoffStorageFullCode,
  handoffDuplicateCode,
  textBookGoneCode,
  textDrmCode,
  textUnsupportedCode,
  textTooLargeCode,
  textUnsafeCode,
  textUnreadableCode,
  // The manager's fallback for a failed file without a code.
  'file-failed',
};

DownloadItem _item(DownloadEntryState state, String? reason, {String? fix}) =>
    DownloadItem(
      entry: DownloadEntry(
        id: 'e1',
        kind: DownloadKind.audiobook,
        bookId: 'b1',
        pluginId: 'mock-store',
        itemId: 'i1',
        title: 'Dracula',
        state: state,
        stateReason: reason,
        attentionFix: fix,
        queueOrder: 1,
        cellularOnce: false,
        enqueuedAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
      bytesDone: 0,
      totalBytes: 1,
      sampledAt: DateTime.utc(2026),
    );

void main() {
  for (final code in _attentionCodes) {
    test('needs-attention code $code has a sentence', () {
      expect(DownloadsText.attentionFor(code), isNotNull);
    });
  }

  for (final reason in WaitingReason.values) {
    test('waiting reason ${reason.code} has a sentence', () {
      final text = DownloadsText.waiting(
        _item(DownloadEntryState.waiting, reason.code).entry,
      );
      expect(text, isNot(DownloadsText.waitingInLine));
    });
  }

  test('the library being full offers Manage storage', () {
    final item = _item(
      DownloadEntryState.needsAttention,
      handoffStorageFullCode,
      fix: handoffStorageFullFix,
    );
    expect(attentionFixesFor(item), [
      AttentionFix.manageStorage,
      AttentionFix.remove,
    ]);
  });

  test('the hand-off sentences say what happened', () {
    expect(
      DownloadsText.attentionFor(handoffDuplicateCode),
      contains('already in your library'),
    );
    expect(
      DownloadsText.attentionFor(handoffStorageFullCode),
      contains('storage'),
    );
    expect(DownloadsText.alreadyFinished, contains('already finished'));
  });
}
