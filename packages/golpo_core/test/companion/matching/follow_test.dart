@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:math';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

/// Audio chapter i is matched to text chapter i, except audio 3 (no match)
/// and audio 9, which is matched to text chapter 12.
const _matches = FollowMatches([0, 1, 2, null, 4, 5, 6, 7, 8, 12]);

final class _Rig {
  _Rig() {
    controller.commands.listen(jumps.add);
    controller.states.listen(states.add);
  }

  final controller = TextFollowController();
  final jumps = <FollowJump>[];
  final states = <TextFollowState>[];

  TextFollowState get state => controller.state;
  FollowJump get lastJump => jumps.last;

  /// Book b, matches, playing [audio], Text tab open, last jump settled.
  static _Rig opened({int audio = 1, bool settle = true}) {
    final rig = _Rig();
    rig.controller
      ..bookChanged('b')
      ..matchesChanged(_matches)
      ..audioChapterChanged(audio)
      ..textOpened();
    if (settle && rig.jumps.isNotEmpty) {
      rig.controller.jumpSettled(rig.lastJump.id);
    }
    return rig;
  }
}

void main() {
  test('audioFor is the reverse lookup of textFor', () {
    expect(_matches.audioFor(12), 9);
    expect(_matches.audioFor(4), 4);
    expect(_matches.audioFor(3), isNull);
    expect(_matches.audioFor(null), isNull);
    expect(const FollowMatches([2, 2]).audioFor(2), 0);
  });

  group('following', () {
    test('entering a matched audio chapter jumps once and announces', () {
      final rig = _Rig.opened();
      rig.jumps.clear();
      rig.controller.audioChapterChanged(2);
      expect(rig.jumps, hasLength(1));
      expect(rig.lastJump.textChapter, 2);
      expect(rig.lastJump.audioChapter, 2);
      expect(rig.lastJump.reason, FollowJumpReason.audioChapter);
      expect(rig.lastJump.announce, isTrue);
      expect(rig.lastJump.toEstimate, isTrue);
      expect(rig.state.following, isTrue);
    });

    test('text chapter numbers come from the match, not the audio index', () {
      final rig = _Rig.opened();
      rig.controller.jumpSettled(rig.lastJump.id);
      rig.controller.audioChapterChanged(9);
      expect(rig.lastJump.textChapter, 12);
    });

    test('playback paused: a seek to another chapter still follows', () {
      // The controller does not see play or pause at all.
      final rig = _Rig.opened(audio: 4);
      rig.jumps.clear();
      rig.controller.audioChapterChanged(7);
      expect(rig.lastJump.textChapter, 7);
    });

    test(
      'the same chapter reported twice, or the same target, is one jump',
      () {
        final rig = _Rig.opened();
        rig.jumps.clear();
        rig.controller
          ..audioChapterChanged(2)
          ..jumpSettled(2)
          ..audioChapterChanged(2);
        expect(rig.jumps, hasLength(1));
        // Another audio chapter matched to the same text chapter: no repeat.
        final rig2 = _Rig();
        rig2.controller
          ..bookChanged('b')
          ..matchesChanged(const FollowMatches([0, 0, 1]))
          ..audioChapterChanged(0)
          ..textOpened();
        rig2.controller.jumpSettled(rig2.lastJump.id);
        rig2.controller.audioChapterChanged(1);
        expect(rig2.jumps, hasLength(1));
      },
    );

    test('an unmatched audio chapter keeps the reader, says why, no jump', () {
      final rig = _Rig.opened(audio: 2);
      rig.jumps.clear();
      rig.controller.audioChapterChanged(3);
      expect(rig.jumps, isEmpty);
      expect(rig.state.following, isTrue);
      expect(rig.state.availability, FollowAvailability.unmatchedChapter);
      expect(rig.state.note, kFollowNoMatchNote);
      expect(rig.state.readerChapter, 2);
      expect(rig.state.indicator.enabled, isFalse);
      expect(rig.state.indicator.label, kFollowNoMatchLabel);
      // Leaving it for a matched chapter follows again.
      rig.controller.audioChapterChanged(4);
      expect(rig.lastJump.textChapter, 4);
      expect(rig.state.note, isNull);
    });

    test('uncertain matches follow like confident ones', () {
      // The controller only sees chapter indexes: an uncertain row is a row.
      final matches = FollowMatches.fromRows(const [
        MatchRow(
          audio: 0,
          text: 3,
          confidence: 0.4,
          uncertain: true,
          manual: false,
        ),
        MatchRow(
          audio: 1,
          text: null,
          confidence: 0,
          uncertain: false,
          manual: false,
        ),
      ]);
      expect(matches.textForAudio, [3, null]);
      final rig = _Rig();
      rig.controller
        ..bookChanged('b')
        ..matchesChanged(matches)
        ..textOpened()
        ..audioChapterChanged(0);
      expect(rig.lastJump.textChapter, 3);
    });

    test('rapid chapter changes coalesce to the last one', () {
      final rig = _Rig.opened(audio: 0);
      rig.jumps.clear();
      rig.controller.audioChapterChanged(1); // jump in flight
      for (final a in [2, 4, 5, 6, 7, 8, 5, 6]) {
        rig.controller.audioChapterChanged(a);
      }
      expect(rig.jumps, hasLength(1));
      rig.controller.jumpSettled(rig.lastJump.id);
      expect(rig.jumps, hasLength(2));
      expect(rig.lastJump.textChapter, 6);
      rig.controller.jumpSettled(rig.lastJump.id);
      expect(rig.jumps, hasLength(2));
    });

    test('a queued target that is back where the reader is issues nothing', () {
      final rig = _Rig.opened(audio: 0);
      rig.jumps.clear();
      rig.controller
        ..audioChapterChanged(1)
        ..audioChapterChanged(5)
        ..audioChapterChanged(1);
      rig.controller.jumpSettled(rig.lastJump.id);
      expect(rig.jumps, hasLength(1));
    });

    test('matches changing under a following reader re-target it', () {
      final rig = _Rig.opened(audio: 1);
      rig.jumps.clear();
      rig.controller.matchesChanged(const FollowMatches([0, 8, 2]));
      expect(rig.jumps, hasLength(1));
      expect(rig.lastJump.textChapter, 8);
      expect(rig.lastJump.reason, FollowJumpReason.retarget);
      expect(rig.lastJump.announce, isFalse);
      // Matches that leave this chapter's target alone move nothing.
      rig.controller
        ..jumpSettled(rig.lastJump.id)
        ..matchesChanged(const FollowMatches([0, 8, 5]));
      expect(rig.jumps, hasLength(1));
      // The chapter became unmatched: nothing moves, the note shows.
      rig.controller.matchesChanged(const FollowMatches([0, null, 5]));
      expect(rig.jumps, hasLength(1));
      expect(rig.state.availability, FollowAvailability.unmatchedChapter);
      // No match list at all.
      rig.controller.matchesChanged(FollowMatches.none);
      expect(rig.state.availability, FollowAvailability.noMatches);
      expect(rig.state.indicator.label, kFollowNoMatchLabel);
      expect(rig.jumps, hasLength(1));
    });

    test('an unmatched chapter that gets a match follows to it', () {
      final rig = _Rig.opened(audio: 3);
      expect(rig.jumps, isEmpty);
      rig.controller.matchesChanged(const FollowMatches([0, 1, 2, 9]));
      expect(rig.lastJump.textChapter, 9);
    });

    test('a chapter without a match but with an estimate can be followed', () {
      // The one-file audiobook with the whole-book estimate on: one stored
      // row, audio chapter 0 without a text chapter.
      final rig = _Rig()
        ..controller.bookChanged('b')
        ..controller.matchesChanged(const FollowMatches([null]))
        ..controller.audioChapterChanged(0)
        ..controller.textOpened();
      expect(rig.state.indicator.enabled, isFalse);
      rig.controller.estimateAvailable(true);
      expect(rig.state.indicator.enabled, isTrue);
      expect(rig.state.indicator.on, isTrue);
      expect(rig.state.indicator.label, kEstimatedPositionLabel);
      expect(rig.state.note, isNull);
      rig.controller.indicatorTapped();
      expect(rig.state.indicator.on, isFalse);
      rig.controller.indicatorTapped();
      expect(rig.state.indicator.on, isTrue);
      expect(rig.jumps, isEmpty);
      rig.controller.estimateAvailable(false);
      expect(rig.state.indicator.enabled, isFalse);
      expect(rig.state.note, kFollowNoMatchNote);
    });

    test('indicator labels', () {
      final rig = _Rig.opened();
      expect(rig.state.indicator.label, kFollowingLabel);
      expect(rig.state.indicator.on, isTrue);
      rig.controller.estimateAvailable(true);
      expect(rig.state.indicator.label, kEstimatedPositionLabel);
      expect(rig.state.indicator.on, isTrue);
      rig.controller.indicatorTapped();
      expect(rig.state.indicator.label, kEstimatedPositionLabel);
      expect(rig.state.indicator.on, isFalse);
      expect(rig.state.indicator.enabled, isTrue);
    });
  });

  group('leaving follow mode', () {
    test('a manual scroll within the chapter sets free and nothing moves', () {
      final rig = _Rig.opened(audio: 4);
      rig.jumps.clear();
      rig.controller.readerScrolled(4, byUser: true);
      expect(rig.state.mode, FollowMode.free);
      expect(rig.state.readerChapter, 4);
      expect(rig.jumps, isEmpty);
      expect(rig.state.indicator.on, isFalse);
    });

    test('a scroll beyond the chapter, a contents pick, a link: free', () {
      for (final act in <void Function(TextFollowController)>[
        (c) => c.readerScrolled(10, byUser: true),
        (c) => c.userNavigated(10),
      ]) {
        final rig = _Rig.opened(audio: 4);
        act(rig.controller);
        expect(rig.state.mode, FollowMode.free);
        expect(rig.state.readerChapter, 10);
      }
    });

    test('free never moves on audio chapter changes', () {
      final rig = _Rig.opened(audio: 4);
      rig.controller.readerScrolled(4, byUser: true);
      rig.jumps.clear();
      for (final a in [5, 3, 9, 0, 7]) {
        rig.controller.audioChapterChanged(a);
      }
      rig.controller.matchesChanged(const FollowMatches([1, 2, 3, 4, 5]));
      expect(rig.jumps, isEmpty);
      expect(rig.state.mode, FollowMode.free);
      expect(rig.state.audioChapter, 7);
    });

    test('a programmatic scroll never sets free', () {
      final rig = _Rig.opened(audio: 1, settle: false);
      rig.controller.readerScrolled(1, byUser: false);
      rig.controller.jumpSettled(rig.lastJump.id);
      // A late report from the jump's own debounce, after it settled.
      rig.controller.readerScrolled(1, byUser: false);
      rig.controller.readerScrolled(1, byUser: false);
      expect(rig.state.following, isTrue);
    });

    test(
      'a user scroll during a pending jump wins; the stale settle is moot',
      () {
        final rig = _Rig.opened(audio: 1, settle: false);
        final id = rig.lastJump.id;
        rig.controller.audioChapterChanged(5); // queued
        rig.controller.readerScrolled(1, byUser: true);
        expect(rig.state.mode, FollowMode.free);
        expect(rig.state.jumpPending, isFalse);
        rig.jumps.clear();
        rig.controller.jumpSettled(id);
        expect(rig.jumps, isEmpty);
        expect(rig.state.mode, FollowMode.free);
      },
    );

    test('scroll reports with the Text tab closed are ignored', () {
      final rig = _Rig.opened();
      rig.controller.textClosed();
      rig.controller.readerScrolled(3, byUser: true);
      rig.controller.userNavigated(3);
      expect(rig.state.mode, FollowMode.following);
    });
  });

  group('turning follow back on', () {
    test('tapping the indicator while free follows to the matched chapter', () {
      final rig = _Rig.opened(audio: 4);
      rig.controller.readerScrolled(10, byUser: true);
      rig.jumps.clear();
      rig.controller.indicatorTapped();
      expect(rig.state.following, isTrue);
      expect(rig.jumps, hasLength(1));
      expect(rig.lastJump.textChapter, 4);
      expect(rig.lastJump.reason, FollowJumpReason.toggle);
      expect(rig.lastJump.toEstimate, isTrue);
    });

    test('tapping while following turns it off; the text stays', () {
      final rig = _Rig.opened();
      rig.jumps.clear();
      rig.controller.indicatorTapped();
      expect(rig.state.mode, FollowMode.free);
      expect(rig.jumps, isEmpty);
    });

    test('tapping while free re-targets even to the chapter shown', () {
      final rig = _Rig.opened(audio: 4);
      rig.controller.readerScrolled(4, byUser: true);
      rig.jumps.clear();
      rig.controller.indicatorTapped();
      expect(rig.jumps, hasLength(1));
      expect(rig.lastJump.textChapter, 4);
    });

    test(
      'the indicator is disabled on an unmatched chapter: a tap is a no-op',
      () {
        final rig = _Rig.opened(audio: 4);
        rig.controller.readerScrolled(4, byUser: true);
        rig.controller.audioChapterChanged(3);
        rig.jumps.clear();
        rig.controller.indicatorTapped();
        expect(rig.state.mode, FollowMode.free);
        expect(rig.jumps, isEmpty);
        expect(rig.state.indicator.enabled, isFalse);
      },
    );

    test('Cover and back to Text re-engages and goes to the estimate', () {
      final rig = _Rig.opened(audio: 4);
      rig.controller.readerScrolled(10, byUser: true);
      rig.controller.audioChapterChanged(6); // free: nothing
      rig.jumps.clear();
      rig.controller.textClosed();
      expect(rig.jumps, isEmpty);
      rig.controller.textOpened(
        saved: const TextFollowLocation(chapterIndex: 6, blockIndex: 3),
        savedWhileFree: true,
      );
      expect(rig.state.following, isTrue);
      expect(rig.jumps, hasLength(1));
      expect(rig.lastJump.textChapter, 6);
      expect(rig.lastJump.reason, FollowJumpReason.tabReturn);
      expect(rig.lastJump.savedLocation, isNull);
    });

    test(
      'Cover and back while the audio chapter is unmatched: following, no jump',
      () {
        final rig = _Rig.opened(audio: 4);
        rig.controller.readerScrolled(4, byUser: true);
        rig.controller.audioChapterChanged(3);
        rig.controller.textClosed();
        rig.jumps.clear();
        rig.controller.textOpened();
        expect(rig.state.following, isTrue);
        expect(rig.jumps, isEmpty);
      },
    );

    test('audio changes while on Cover are applied on return, once', () {
      final rig = _Rig.opened(audio: 1);
      rig.controller.textClosed();
      rig.jumps.clear();
      rig.controller
        ..audioChapterChanged(5)
        ..audioChapterChanged(6);
      expect(rig.jumps, isEmpty);
      rig.controller.textOpened();
      expect(rig.jumps, hasLength(1));
      expect(rig.lastJump.textChapter, 6);
    });

    test('Listen from this chapter sets following without a second jump', () {
      final rig = _Rig.opened(audio: 4);
      rig.controller.userNavigated(
        9,
      ); // reader shows text 9, matched to audio 8
      rig.jumps.clear();
      rig.controller.listenFromChapter(8);
      expect(rig.state.following, isTrue);
      rig.controller.audioChapterChanged(8); // the seek lands
      expect(rig.jumps, isEmpty);
      rig.controller.audioChapterChanged(9);
      expect(rig.lastJump.textChapter, 12);
    });
  });

  group('open-tab rule', () {
    test(
      'no saved position: the estimated paragraph of the matched chapter',
      () {
        final rig = _Rig();
        rig.controller
          ..bookChanged('b')
          ..matchesChanged(_matches)
          ..audioChapterChanged(7)
          ..textOpened();
        expect(rig.jumps, hasLength(1));
        expect(rig.lastJump.textChapter, 7);
        expect(rig.lastJump.reason, FollowJumpReason.openEstimate);
        expect(rig.lastJump.toEstimate, isTrue);
        expect(rig.state.following, isTrue);
      },
    );

    test('saved while free, in the matched chapter: the saved place wins', () {
      final rig = _Rig();
      const saved = TextFollowLocation(
        chapterIndex: 7,
        blockIndex: 4,
        charOffset: 12,
      );
      rig.controller
        ..bookChanged('b')
        ..matchesChanged(_matches)
        ..audioChapterChanged(7)
        ..textOpened(saved: saved, savedWhileFree: true);
      expect(rig.lastJump.reason, FollowJumpReason.openSaved);
      expect(rig.lastJump.savedLocation, saved);
      expect(rig.lastJump.textChapter, 7);
      expect(rig.lastJump.toEstimate, isFalse);
      expect(rig.state.following, isTrue);
    });

    test(
      'saved while following: the estimate wins even in the same chapter',
      () {
        final rig = _Rig();
        rig.controller
          ..bookChanged('b')
          ..matchesChanged(_matches)
          ..audioChapterChanged(7)
          ..textOpened(
            saved: const TextFollowLocation(chapterIndex: 7, blockIndex: 4),
          );
        expect(rig.lastJump.reason, FollowJumpReason.openEstimate);
      },
    );

    test('saved in another chapter than the match: the estimate wins', () {
      final rig = _Rig();
      rig.controller
        ..bookChanged('b')
        ..matchesChanged(_matches)
        ..audioChapterChanged(7)
        ..textOpened(
          saved: const TextFollowLocation(chapterIndex: 2),
          savedWhileFree: true,
        );
      expect(rig.lastJump.reason, FollowJumpReason.openEstimate);
      expect(rig.lastJump.textChapter, 7);
    });

    test('opening on an unmatched audio chapter issues no jump', () {
      final rig = _Rig();
      rig.controller
        ..bookChanged('b')
        ..matchesChanged(_matches)
        ..audioChapterChanged(3)
        ..textOpened(
          saved: const TextFollowLocation(chapterIndex: 2),
          savedWhileFree: true,
        );
      expect(rig.jumps, isEmpty);
      expect(rig.state.following, isTrue);
      expect(rig.state.note, kFollowNoMatchNote);
    });

    test('opening before the audio chapter is known waits for it', () {
      final rig = _Rig();
      rig.controller
        ..bookChanged('b')
        ..matchesChanged(_matches)
        ..textOpened();
      expect(rig.jumps, isEmpty);
      rig.controller.audioChapterChanged(2);
      expect(rig.lastJump.textChapter, 2);
    });
  });

  group('book change', () {
    test('resets to following, closed, no matches, drops pending jumps', () {
      final rig = _Rig.opened(audio: 1, settle: false);
      final id = rig.lastJump.id;
      rig.controller.readerScrolled(1, byUser: true);
      rig.controller.bookChanged('other');
      expect(rig.state, TextFollowState.initial);
      rig.jumps.clear();
      rig.controller.jumpSettled(id);
      rig.controller.audioChapterChanged(2);
      expect(rig.jumps, isEmpty);
      // The first open of the new book applies the open rule again.
      rig.controller
        ..matchesChanged(_matches)
        ..textOpened();
      expect(rig.lastJump.reason, FollowJumpReason.openEstimate);
    });

    test('the same book again changes nothing', () {
      final rig = _Rig.opened();
      final before = rig.state;
      rig.controller.bookChanged('b');
      expect(rig.state, before);
    });
  });

  group('bound streams', () {
    test('audio chapters and matches arrive through fake streams', () async {
      final rig = _Rig();
      final audio = StreamController<int?>(sync: true);
      final matches = StreamController<FollowMatches>(sync: true);
      rig.controller.bind(audioChapters: audio.stream, matches: matches.stream);
      rig.controller
        ..bookChanged('b')
        ..textOpened();
      matches.add(_matches);
      audio.add(2);
      expect(rig.lastJump.textChapter, 2);
      rig.controller.jumpSettled(rig.lastJump.id);
      audio.add(5);
      expect(rig.lastJump.textChapter, 5);
      await rig.controller.dispose();
      await audio.close();
      await matches.close();
    });

    test('states are emitted only on real changes', () {
      final rig = _Rig.opened();
      final count = rig.states.length;
      rig.controller
        ..audioChapterChanged(1)
        ..matchesChanged(_matches)
        ..estimateAvailable(false);
      expect(rig.states, hasLength(count));
    });
  });

  group('transition table', () {
    // Every state against every input: mode after ('F' following, 'f' free)
    // and the number of jumps the input issued.
    final setups = <String, _Rig Function()>{
      'following-idle': () => _Rig.opened(audio: 1),
      'following-pending': () => _Rig.opened(audio: 1, settle: false),
      'free-idle': () {
        final r = _Rig.opened(audio: 1);
        r.controller.readerScrolled(1, byUser: true);
        return r;
      },
      'closed-following': () {
        final r = _Rig.opened(audio: 1);
        r.controller.textClosed();
        return r;
      },
      'closed-free': () {
        final r = _Rig.opened(audio: 1);
        r.controller.readerScrolled(1, byUser: true);
        r.controller.textClosed();
        return r;
      },
      'unmatched-following': () => _Rig.opened(audio: 3),
      'fresh': () {
        final r = _Rig();
        r.controller.bookChanged('b');
        return r;
      },
    };
    final inputs = <String, void Function(_Rig)>{
      'audioMatched': (r) => r.controller.audioChapterChanged(5),
      'audioUnmatched': (r) => r.controller.audioChapterChanged(3),
      'retarget': (r) =>
          r.controller.matchesChanged(const FollowMatches([0, 8, 2, 8, 4])),
      'userScroll': (r) => r.controller.readerScrolled(1, byUser: true),
      'progScroll': (r) => r.controller.readerScrolled(2, byUser: false),
      'navigate': (r) => r.controller.userNavigated(9),
      'tap': (r) => r.controller.indicatorTapped(),
      'open': (r) => r.controller.textOpened(),
      'close': (r) => r.controller.textClosed(),
      'settle': (r) =>
          r.controller.jumpSettled(r.jumps.isEmpty ? 999 : r.jumps.last.id),
      'listen': (r) => r.controller.listenFromChapter(1),
      'book': (r) => r.controller.bookChanged('other'),
    };
    const expected = <String, String>{
      'following-idle/audioMatched': 'F1',
      'following-idle/audioUnmatched': 'F0',
      'following-idle/retarget': 'F1',
      'following-idle/userScroll': 'f0',
      'following-idle/progScroll': 'F0',
      'following-idle/navigate': 'f0',
      'following-idle/tap': 'f0',
      'following-idle/open': 'F0',
      'following-idle/close': 'F0',
      'following-idle/settle': 'F0',
      'following-idle/listen': 'F0',
      'following-idle/book': 'F0',
      'following-pending/audioMatched': 'F0',
      'following-pending/audioUnmatched': 'F0',
      'following-pending/retarget': 'F0',
      'following-pending/userScroll': 'f0',
      'following-pending/progScroll': 'F0',
      'following-pending/navigate': 'f0',
      'following-pending/tap': 'f0',
      'following-pending/open': 'F0',
      'following-pending/close': 'F0',
      'following-pending/settle': 'F0',
      'following-pending/listen': 'F0',
      'following-pending/book': 'F0',
      'free-idle/audioMatched': 'f0',
      'free-idle/audioUnmatched': 'f0',
      'free-idle/retarget': 'f0',
      'free-idle/userScroll': 'f0',
      'free-idle/progScroll': 'f0',
      'free-idle/navigate': 'f0',
      'free-idle/tap': 'F1',
      'free-idle/open': 'f0',
      'free-idle/close': 'f0',
      'free-idle/settle': 'f0',
      'free-idle/listen': 'F0',
      'free-idle/book': 'F0',
      'closed-following/audioMatched': 'F0',
      'closed-following/audioUnmatched': 'F0',
      'closed-following/retarget': 'F0',
      'closed-following/userScroll': 'F0',
      'closed-following/progScroll': 'F0',
      'closed-following/navigate': 'F0',
      'closed-following/tap': 'F0',
      'closed-following/open': 'F1',
      'closed-following/close': 'F0',
      'closed-following/settle': 'F0',
      'closed-following/listen': 'F0',
      'closed-following/book': 'F0',
      'closed-free/audioMatched': 'f0',
      'closed-free/audioUnmatched': 'f0',
      'closed-free/retarget': 'f0',
      'closed-free/userScroll': 'f0',
      'closed-free/progScroll': 'f0',
      'closed-free/navigate': 'f0',
      'closed-free/tap': 'f0',
      'closed-free/open': 'F1',
      'closed-free/close': 'f0',
      'closed-free/settle': 'f0',
      'closed-free/listen': 'F0',
      'closed-free/book': 'F0',
      'unmatched-following/audioMatched': 'F1',
      'unmatched-following/audioUnmatched': 'F0',
      'unmatched-following/retarget': 'F1',
      'unmatched-following/userScroll': 'f0',
      'unmatched-following/progScroll': 'F0',
      'unmatched-following/navigate': 'f0',
      'unmatched-following/tap': 'F0',
      'unmatched-following/open': 'F0',
      'unmatched-following/close': 'F0',
      'unmatched-following/settle': 'F0',
      'unmatched-following/listen': 'F0',
      'unmatched-following/book': 'F0',
      'fresh/audioMatched': 'F0',
      'fresh/audioUnmatched': 'F0',
      'fresh/retarget': 'F0',
      'fresh/userScroll': 'F0',
      'fresh/progScroll': 'F0',
      'fresh/navigate': 'F0',
      'fresh/tap': 'F0',
      'fresh/open': 'F0',
      'fresh/close': 'F0',
      'fresh/settle': 'F0',
      'fresh/listen': 'F0',
      'fresh/book': 'F0',
    };

    test('the table covers every state and input', () {
      expect(expected.length, setups.length * inputs.length);
      for (final s in setups.keys) {
        for (final i in inputs.keys) {
          expect(expected, contains('$s/$i'));
        }
      }
    });

    for (final s in setups.keys) {
      for (final i in inputs.keys) {
        test('$s + $i = ${expected['$s/$i']}', () {
          final rig = setups[s]!();
          final before = rig.jumps.length;
          inputs[i]!(rig);
          final mode = rig.state.following ? 'F' : 'f';
          expect('$mode${rig.jumps.length - before}', expected['$s/$i']);
        });
      }
    }
  });

  group('random walk', () {
    for (final seed in [1, 7, 42, 2026]) {
      test('invariants hold over 4000 random inputs (seed $seed)', () {
        final random = Random(seed);
        final rig = _Rig();
        final c = rig.controller;
        // The reader as a model: it obeys jumps and reports them.
        int? readerChapter;
        var deferred = <int>[];
        var opened = false;
        c.commands.listen((jump) {
          readerChapter = jump.savedLocation?.chapterIndex ?? jump.textChapter;
          c.readerScrolled(readerChapter!, byUser: false);
          if (random.nextBool()) {
            c.jumpSettled(jump.id);
          } else {
            deferred.add(jump.id);
          }
        });
        c.bookChanged('b');
        const maps = [
          FollowMatches([0, 1, 2, null, 4, 5, 6, 7, 8, 12]),
          FollowMatches([0, 1, 2, 3, 4, 5, 6, 7, 8, 9]),
          FollowMatches([null, null, 2, 2, 4, null, 6]),
          FollowMatches.none,
        ];
        var matches = maps[0];
        c.matchesChanged(matches);
        for (var step = 0; step < 4000; step++) {
          final before = rig.state;
          final jumpsBefore = rig.jumps.length;
          final kind = random.nextInt(12);
          var movesAllowedWhenFree = false;
          switch (kind) {
            case 0:
            case 1:
            case 2:
              c.audioChapterChanged(
                random.nextInt(12) == 0 ? null : random.nextInt(10),
              );
            case 3:
              matches = maps[random.nextInt(maps.length)];
              c.matchesChanged(matches);
            case 4:
              readerChapter = random.nextInt(13);
              c.readerScrolled(readerChapter!, byUser: true);
            case 5:
              readerChapter = random.nextInt(13);
              c.userNavigated(readerChapter!);
            case 6:
              movesAllowedWhenFree = true;
              c.indicatorTapped();
            case 7:
              if (opened) {
                opened = false;
                c.textClosed();
              } else {
                opened = true;
                movesAllowedWhenFree = true;
                final saved = random.nextBool()
                    ? TextFollowLocation(chapterIndex: random.nextInt(10))
                    : null;
                c.textOpened(saved: saved, savedWhileFree: random.nextBool());
              }
            case 8:
              if (deferred.isNotEmpty) {
                c.jumpSettled(
                  deferred.removeAt(random.nextInt(deferred.length)),
                );
              }
            case 9:
              // "Listen from this chapter": the reader shows the text of
              // audio chapter a, then audio seeks there.
              final a = random.nextInt(10);
              final t = matches.textFor(a);
              if (t != null && opened) {
                readerChapter = t;
                c.readerScrolled(t, byUser: true);
                c.listenFromChapter(a);
                c.audioChapterChanged(a);
              }
            case 10:
              c.estimateAvailable(random.nextBool());
            case 11:
              if (random.nextInt(40) == 0) {
                c.bookChanged('book-$step');
                opened = false;
                deferred = [];
                matches = maps[0];
                c.matchesChanged(matches);
                readerChapter = null;
              }
          }
          final issued = rig.jumps.sublist(jumpsBefore);
          // Free never moves: only the toggle and a (re)open may jump.
          if (before.mode == FollowMode.free &&
              before.textOpen &&
              !movesAllowedWhenFree) {
            expect(issued, isEmpty, reason: 'step $step kind $kind');
          }
          // Nothing is ever issued while the Text tab is closed, except by
          // opening it.
          if (!rig.state.textOpen) {
            expect(issued, isEmpty, reason: 'step $step kind $kind');
          }
          // No jump to an unmatched chapter.
          for (final j in issued) {
            expect(
              j.savedLocation?.chapterIndex ?? j.textChapter,
              j.textChapter,
            );
            expect(matches.textFor(j.audioChapter), j.textChapter);
          }
          // Following and settled: the reader is on the audio's match.
          final s = rig.state;
          if (s.following &&
              s.textOpen &&
              !s.jumpPending &&
              s.targetTextChapter != null &&
              readerChapter != null) {
            expect(
              readerChapter,
              s.targetTextChapter,
              reason: 'step $step kind $kind state $s',
            );
          }
        }
      });
    }
  });
}
