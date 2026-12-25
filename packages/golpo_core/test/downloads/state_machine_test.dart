import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  group('entry machine', () {
    // Every (event, state) pair, listed outright so a new state or event
    // breaks this table instead of being silently refused or allowed.
    const S = DownloadEntryState.values;
    final allowed = <(EntryEvent, DownloadEntryState), DownloadEntryState?>{
      (EntryEvent.start, DownloadEntryState.queued): DownloadEntryState.active,
      (EntryEvent.start, DownloadEntryState.waiting): DownloadEntryState.active,
      (EntryEvent.hold, DownloadEntryState.queued): DownloadEntryState.waiting,
      (EntryEvent.hold, DownloadEntryState.waiting): DownloadEntryState.waiting,
      (EntryEvent.hold, DownloadEntryState.active): DownloadEntryState.waiting,
      (EntryEvent.release, DownloadEntryState.waiting):
          DownloadEntryState.queued,
      (EntryEvent.pause, DownloadEntryState.queued): DownloadEntryState.paused,
      (EntryEvent.pause, DownloadEntryState.waiting): DownloadEntryState.paused,
      (EntryEvent.pause, DownloadEntryState.active): DownloadEntryState.paused,
      (EntryEvent.resume, DownloadEntryState.paused): DownloadEntryState.queued,
      (EntryEvent.needAttention, DownloadEntryState.preparing):
          DownloadEntryState.needsAttention,
      (EntryEvent.needAttention, DownloadEntryState.queued):
          DownloadEntryState.needsAttention,
      (EntryEvent.needAttention, DownloadEntryState.waiting):
          DownloadEntryState.needsAttention,
      (EntryEvent.needAttention, DownloadEntryState.active):
          DownloadEntryState.needsAttention,
      (EntryEvent.needAttention, DownloadEntryState.needsAttention):
          DownloadEntryState.needsAttention,
      (EntryEvent.retry, DownloadEntryState.needsAttention):
          DownloadEntryState.queued,
      (EntryEvent.finish, DownloadEntryState.active):
          DownloadEntryState.finished,
      (EntryEvent.cancel, DownloadEntryState.preparing): null,
      (EntryEvent.cancel, DownloadEntryState.queued): null,
      (EntryEvent.cancel, DownloadEntryState.waiting): null,
      (EntryEvent.cancel, DownloadEntryState.active): null,
      (EntryEvent.cancel, DownloadEntryState.paused): null,
      (EntryEvent.cancel, DownloadEntryState.needsAttention): null,
      (EntryEvent.remove, DownloadEntryState.finished): null,
      (EntryEvent.recover, DownloadEntryState.active):
          DownloadEntryState.queued,
      // A download the plugin is still preparing (design D15): it has no
      // files, so only these three moves exist for it.
      (EntryEvent.prepareAgain, DownloadEntryState.needsAttention):
          DownloadEntryState.preparing,
    };

    test('covers all 84 pairs: 26 allowed, the rest refused', () {
      expect(EntryEvent.values.length * S.length, 84);
      expect(allowed.length, 26);
    });

    for (final event in EntryEvent.values) {
      for (final from in S) {
        final key = (event, from);
        test('$from + $event', () {
          final result = entryTransition(
            from,
            event,
            reason: 'some-reason',
            fix: 'some-fix',
          );
          if (!allowed.containsKey(key)) {
            expect(
              result,
              isA<EntryRefused>().having(
                (r) => r.rejection,
                'rejection',
                TransitionRejection.notAllowed,
              ),
            );
          } else if (allowed[key] == null) {
            expect(result, isA<EntryRemoved>());
          } else {
            expect(result, isA<EntryMoved>());
            expect((result as EntryMoved).state, allowed[key]);
          }
        });
      }
    }

    test('hold and needAttention carry reason and fix; others clear them', () {
      expect(
        entryTransition(
          DownloadEntryState.active,
          EntryEvent.hold,
          reason: 'waiting-for-wifi',
        ),
        const EntryMoved(
          DownloadEntryState.waiting,
          stateReason: 'waiting-for-wifi',
        ),
      );
      expect(
        entryTransition(
          DownloadEntryState.active,
          EntryEvent.needAttention,
          reason: 'auth-required',
          fix: 'sign-in',
        ),
        const EntryMoved(
          DownloadEntryState.needsAttention,
          stateReason: 'auth-required',
          attentionFix: 'sign-in',
        ),
      );
      expect(
        entryTransition(
          DownloadEntryState.needsAttention,
          EntryEvent.retry,
          reason: 'ignored',
        ),
        const EntryMoved(DownloadEntryState.queued),
      );
    });

    test('hold and needAttention without a reason are refused', () {
      for (final event in [EntryEvent.hold, EntryEvent.needAttention]) {
        for (final reason in [null, '']) {
          expect(
            entryTransition(DownloadEntryState.active, event, reason: reason),
            isA<EntryRefused>().having(
              (r) => r.rejection,
              'rejection',
              TransitionRejection.missingReason,
            ),
          );
        }
      }
    });

    test('a finished entry only accepts remove', () {
      for (final event in EntryEvent.values) {
        final r = entryTransition(
          DownloadEntryState.finished,
          event,
          reason: 'x',
        );
        expect(r is EntryRemoved, event == EntryEvent.remove, reason: '$event');
      }
    });
  });

  group('file machine', () {
    const S = DownloadFileState.values;
    final allowed = <(FileEvent, DownloadFileState), DownloadFileState>{
      (FileEvent.begin, DownloadFileState.pending):
          DownloadFileState.transferring,
      (FileEvent.interrupt, DownloadFileState.transferring):
          DownloadFileState.pending,
      (FileEvent.transferred, DownloadFileState.transferring):
          DownloadFileState.downloaded,
      (FileEvent.verify, DownloadFileState.downloaded):
          DownloadFileState.verifying,
      (FileEvent.verifiedPlain, DownloadFileState.verifying):
          DownloadFileState.complete,
      (FileEvent.verifiedEncrypted, DownloadFileState.verifying):
          DownloadFileState.decrypting,
      (FileEvent.discard, DownloadFileState.verifying):
          DownloadFileState.pending,
      (FileEvent.decrypted, DownloadFileState.decrypting):
          DownloadFileState.complete,
      (FileEvent.fail, DownloadFileState.pending): DownloadFileState.failed,
      (FileEvent.fail, DownloadFileState.transferring):
          DownloadFileState.failed,
      (FileEvent.fail, DownloadFileState.downloaded): DownloadFileState.failed,
      (FileEvent.fail, DownloadFileState.verifying): DownloadFileState.failed,
      (FileEvent.fail, DownloadFileState.decrypting): DownloadFileState.failed,
      (FileEvent.retry, DownloadFileState.failed): DownloadFileState.pending,
      (FileEvent.recover, DownloadFileState.transferring):
          DownloadFileState.pending,
      (FileEvent.recover, DownloadFileState.verifying):
          DownloadFileState.downloaded,
      (FileEvent.recover, DownloadFileState.decrypting):
          DownloadFileState.downloaded,
      (FileEvent.lost, DownloadFileState.downloaded): DownloadFileState.pending,
      (FileEvent.lost, DownloadFileState.complete): DownloadFileState.pending,
    };

    test('covers all 84 pairs: 19 allowed, the rest refused', () {
      expect(FileEvent.values.length * S.length, 84);
      expect(allowed.length, 19);
    });

    for (final event in FileEvent.values) {
      for (final from in S) {
        test('$from + $event', () {
          final result = fileTransition(from, event, errorCode: 'code');
          final to = allowed[(event, from)];
          if (to == null) {
            expect(
              result,
              isA<FileRefused>().having(
                (r) => r.rejection,
                'rejection',
                TransitionRejection.notAllowed,
              ),
            );
          } else {
            expect(
              result,
              FileMoved(to, errorCode: event == FileEvent.fail ? 'code' : null),
            );
          }
        });
      }
    }

    test('fail without an error code is refused', () {
      expect(
        fileTransition(DownloadFileState.transferring, FileEvent.fail),
        isA<FileRefused>().having(
          (r) => r.rejection,
          'rejection',
          TransitionRejection.missingReason,
        ),
      );
    });

    test('a complete file accepts nothing but lost data at launch', () {
      for (final event in FileEvent.values) {
        final result = fileTransition(
          DownloadFileState.complete,
          event,
          errorCode: 'x',
        );
        if (event == FileEvent.lost) {
          expect(result, const FileMoved(DownloadFileState.pending));
        } else {
          expect(result, isA<FileRefused>(), reason: '$event');
        }
      }
    });
  });

  group('descriptor limits', () {
    List<int> sizes(int count, [int each = 1]) => List.filled(count, each);

    test('limits are 500 files, 4 GiB a file, 20 GiB in all', () {
      expect(DownloadLimits.maxFiles, 500);
      expect(DownloadLimits.maxFileBytes, 4 * 1024 * 1024 * 1024);
      expect(DownloadLimits.maxTotalBytes, 20 * 1024 * 1024 * 1024);
    });

    test('exactly at every limit passes', () {
      expect(checkDownloadSizes(sizes(500)), isNull);
      expect(checkDownloadSizes([DownloadLimits.maxFileBytes]), isNull);
      expect(checkDownloadSizes(sizes(5, DownloadLimits.maxFileBytes)), isNull);
    });

    test('501 files is too many', () {
      expect(
        checkDownloadSizes(sizes(501)),
        DownloadLimitViolation.tooManyFiles,
      );
    });

    test('a file of 4294967297 bytes is too large', () {
      expect(
        checkDownloadSizes([4294967297]),
        DownloadLimitViolation.fileTooLarge,
      );
    });

    test('a total of 21474836481 bytes is too large', () {
      expect(
        checkDownloadSizes([...sizes(5, DownloadLimits.maxFileBytes), 1]),
        DownloadLimitViolation.totalTooLarge,
      );
    });

    test('no files is refused', () {
      expect(checkDownloadSizes([]), DownloadLimitViolation.noFiles);
    });

    test('every violation rejects as invalid-descriptor with a message', () {
      for (final v in DownloadLimitViolation.values) {
        expect(v.code, 'invalid-descriptor');
        expect(v.userMessage, isNotEmpty);
      }
    });
  });
}
