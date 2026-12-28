@Timeout(Duration(seconds: 30))
library;

import 'dart:math';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

EstimatedPosition at(int block, {int chapter = 3, double f = 0}) =>
    EstimatedPosition(
      chapter: chapter,
      block: block,
      word: block * 100 + 1,
      blockFraction: f,
    );

ViewportFacts zone(double m, {bool inView = true}) =>
    ViewportFacts(markerFraction: m, blockInView: inView);

const inZone = ViewportFacts(markerFraction: 0.4, blockInView: true);
const below = ViewportFacts(markerFraction: 0.8, blockInView: true);
const offBelow = ViewportFacts(markerFraction: 1.4, blockInView: false);
const offAbove = ViewportFacts(markerFraction: -0.5, blockInView: false);

void main() {
  late Duration clock;
  late AutoScrollPolicy policy;

  setUp(() {
    clock = Duration.zero;
    policy = AutoScrollPolicy(now: () => clock);
  });

  ScrollCommand? sample(
    EstimatedPosition? p,
    ViewportFacts v, {
    bool following = true,
    bool reduced = false,
    bool jump = false,
    int? startOnly,
  }) => policy.sample(
    following: following,
    position: p,
    startOnlyChapter: startOnly,
    viewport: v,
    reducedMotion: reduced,
    jumpInFlight: jump,
  );

  /// Gets past the initial landing so tests start settled in the zone.
  void settle([EstimatedPosition? p]) {
    final c = sample(p ?? at(5), below)!;
    policy.scrollFinished(c.id);
    clock += const Duration(seconds: 3);
  }

  test('the constants are the design numbers', () {
    expect(kAutoScrollZoneTop, 0.15);
    expect(kAutoScrollZoneBottom, 0.65);
    expect(kAutoScrollMinInterval, const Duration(seconds: 2));
    expect(kAutoScrollAnchor, 0.30);
    expect(kAutoScrollDuration, const Duration(milliseconds: 400));
    expect(kAutoScrollSampleRate, 1);
  });

  test('the first sample while following lands at the estimate', () {
    final c = sample(at(5, f: 0.5), inZone)!;
    expect(c.reason, AutoScrollReason.refollow);
    expect(c.block, 5);
    expect(c.blockFraction, 0.5);
    expect(c.viewportAnchor, 0.30);
    expect(c.animated, isTrue);
    expect(c.duration, const Duration(milliseconds: 400));
  });

  test('a backward move inside a block taller than the page scrolls when the '
      'place is out of view, and only then', () {
    settle(at(5, f: 0.8));
    expect(sample(at(5, f: 0.8), inZone), isNull);
    expect(sample(at(5, f: 0.75), zone(0.05)), isNull);
    final c = sample(at(5, f: 0.1), zone(-1.2))!;
    expect(c.reason, AutoScrollReason.backwardOutOfView);
    expect((c.block, c.blockFraction), (5, 0.1));
  });

  test('inside the zone nothing scrolls, edges included', () {
    settle();
    for (final m in [0.15, 0.3, 0.65]) {
      clock += const Duration(seconds: 1);
      expect(sample(at(5), zone(m)), isNull, reason: '$m');
    }
    expect(policy.hasPending, isFalse);
  });

  test('leaving the zone scrolls once, then waits for the new place', () {
    settle();
    final c = sample(at(7), below)!;
    expect(c.reason, AutoScrollReason.leftZone);
    expect(c.block, 7);
    // Stale facts before the reader finished: no second scroll.
    clock += const Duration(seconds: 1);
    expect(sample(at(7), below), isNull);
    policy.scrollFinished(c.id);
    clock += const Duration(seconds: 3);
    expect(sample(at(7), inZone), isNull);
  });

  test('a need inside the interval waits and is issued when it passes', () {
    settle();
    final c = sample(at(6), below)!;
    policy.scrollFinished(c.id);
    clock += const Duration(seconds: 1);
    expect(sample(at(8), below), isNull);
    expect(policy.hasPending, isTrue);
    clock += const Duration(seconds: 1);
    final next = sample(at(8), below)!;
    expect(next.block, 8);
    expect(policy.hasPending, isFalse);
  });

  test('a pending need that went away is dropped', () {
    settle();
    final c = sample(at(6), below)!;
    policy.scrollFinished(c.id);
    clock += const Duration(seconds: 1);
    sample(at(8), below);
    expect(policy.hasPending, isTrue);
    clock += const Duration(seconds: 3);
    expect(sample(at(8), inZone), isNull);
    expect(policy.hasPending, isFalse);
  });

  test('forward past the top edge (marker above the zone) scrolls', () {
    settle();
    expect(sample(at(5), zone(0.05))?.reason, AutoScrollReason.leftZone);
  });

  group('seeks', () {
    for (final back in [
      const Duration(seconds: 5),
      const Duration(seconds: 30),
    ]) {
      test('back ${back.inSeconds} s with the block in view: no scroll', () {
        settle(at(9));
        expect(sample(at(8), zone(0.1)), isNull);
      });
    }

    test('back 10 min, block out of view above: scrolls (ease-out)', () {
      settle(at(40));
      final c = sample(at(5), offAbove)!;
      expect(c.reason, AutoScrollReason.backwardOutOfView);
      expect(c.block, 5);
      expect(c.animated, isTrue);
    });

    test('back, block in view but outside the zone, still no scroll', () {
      settle(at(10));
      expect(sample(at(9), zone(0.7)), isNull);
    });

    test('forward 5 s still in the zone: no scroll', () {
      settle();
      expect(sample(at(5, f: 0.2), inZone), isNull);
    });

    test('forward 30 s past the zone: scrolls', () {
      settle();
      expect(sample(at(9), below)?.reason, AutoScrollReason.leftZone);
    });

    test('forward 10 min, block off screen below: scrolls', () {
      settle();
      expect(sample(at(60), offBelow)?.block, 60);
    });

    test('a block that is not laid out lands', () {
      settle();
      expect(sample(at(60), const ViewportFacts.notLaidOut())?.block, 60);
    });
  });

  group('reduced motion', () {
    test('same decisions, instant commands', () {
      final a = AutoScrollPolicy(now: () => clock);
      final b = AutoScrollPolicy(now: () => clock);
      for (var i = 0; i < 40; i++) {
        final p = at(i ~/ 2);
        final v = i % 5 == 0 ? below : inZone;
        final x = a.sample(following: true, position: p, viewport: v);
        final y = b.sample(
          following: true,
          position: p,
          viewport: v,
          reducedMotion: true,
        );
        expect(y == null, x == null, reason: 'step $i');
        if (x != null) {
          a.scrollFinished(x.id);
          b.scrollFinished(y!.id);
          expect(x.block, y.block);
          expect(x.animated, isTrue);
          expect(y.animated, isFalse);
          expect(y.duration, Duration.zero);
        }
        clock += const Duration(seconds: 1);
      }
    });
  });

  group('free and following', () {
    test('free never moves, drops pending, even on a chapter change', () {
      settle();
      final c = sample(at(6), below)!;
      policy.scrollFinished(c.id);
      clock += const Duration(seconds: 1);
      sample(at(8), below);
      expect(policy.hasPending, isTrue);
      expect(sample(at(8), below, following: false), isNull);
      expect(policy.hasPending, isFalse);
      clock += const Duration(seconds: 10);
      expect(sample(at(0, chapter: 4), offBelow, following: false), isNull);
    });

    test('free to following lands immediately, ignoring the interval', () {
      settle();
      final c = sample(at(6), below)!;
      policy.scrollFinished(c.id);
      sample(at(6), below, following: false);
      final r = sample(at(6), inZone)!;
      expect(r.reason, AutoScrollReason.refollow);
      expect(r.block, 6);
    });

    test('refollowed() lands without a visible mode change', () {
      settle();
      policy.refollowed();
      expect(sample(at(5), inZone)?.reason, AutoScrollReason.refollow);
      expect(sample(at(5), inZone), isNull);
    });

    test('an interrupted scroll is not retried', () {
      settle();
      final c = sample(at(7), below)!;
      policy.scrollInterrupted(c.id);
      clock += const Duration(seconds: 5);
      expect(sample(at(7), below, following: false), isNull);
    });

    test('the interrupted need is not pending either', () {
      settle();
      final c = sample(at(7), below)!;
      policy.scrollInterrupted(c.id);
      expect(policy.commandInFlight, isFalse);
      expect(policy.hasPending, isFalse);
    });
  });

  group('chapter change and the follow controller jump', () {
    test('following: lands at the new chapter estimate once', () {
      settle();
      clock += const Duration(seconds: 2);
      final c = sample(at(1, chapter: 4), const ViewportFacts.notLaidOut())!;
      expect(c.reason, AutoScrollReason.chapterChange);
      expect(c.chapter, 4);
      policy.scrollFinished(c.id);
      clock += const Duration(seconds: 3);
      expect(sample(at(1, chapter: 4), inZone), isNull);
    });

    test('a FollowJump in flight holds everything; its landing counts', () {
      settle();
      expect(
        sample(at(1, chapter: 4), const ViewportFacts.notLaidOut(), jump: true),
        isNull,
      );
      clock += const Duration(seconds: 5);
      expect(
        sample(at(1, chapter: 4), const ViewportFacts.notLaidOut(), jump: true),
        isNull,
      );
      policy.followJumpLanded();
      expect(sample(at(1, chapter: 4), inZone), isNull);
      // and the interval restarted at the landing
      final c = sample(at(3, chapter: 4), below);
      expect(c, isNull);
      expect(policy.hasPending, isTrue);
    });

    test('a toggle jump satisfies the re-follow: no second landing', () {
      settle();
      sample(at(5), inZone, following: false);
      expect(sample(at(5), inZone, jump: true), isNull);
      policy.followJumpLanded();
      expect(sample(at(5), inZone), isNull);
    });

    test('a saved-place jump holds until the estimate reaches the zone', () {
      settle();
      sample(at(5), inZone, following: false);
      expect(sample(at(5), inZone, jump: true), isNull);
      policy.followJumpLanded(atEstimate: false);
      clock += const Duration(seconds: 10);
      expect(sample(at(9), offBelow), isNull);
      expect(sample(at(10), inZone), isNull);
      clock += const Duration(seconds: 10);
      expect(sample(at(11), below)?.reason, AutoScrollReason.leftZone);
    });
  });

  group('start-only chapters', () {
    test('one landing at the start, then nothing', () {
      final c = sample(null, const ViewportFacts.notLaidOut(), startOnly: 2)!;
      expect(c.chapter, 2);
      expect(c.block, 0);
      expect(c.blockFraction, 0);
      policy.scrollFinished(c.id);
      for (var i = 0; i < 10; i++) {
        clock += const Duration(seconds: 1);
        expect(sample(null, inZone, startOnly: 2), isNull);
        expect(sample(null, offBelow, startOnly: 2), isNull);
      }
    });

    test('a FollowJump landing counts as the one landing', () {
      expect(sample(null, inZone, startOnly: 2, jump: true), isNull);
      policy.followJumpLanded();
      clock += const Duration(seconds: 5);
      expect(sample(null, inZone, startOnly: 2), isNull);
    });
  });

  test('no estimate: no commands', () {
    for (var i = 0; i < 5; i++) {
      expect(sample(null, offBelow), isNull);
      clock += const Duration(seconds: 1);
    }
  });

  group('a 9 hour chapter at 1 Hz', () {
    // 810 blocks of 120 px in an 800 px viewport; the place advances 0.025
    // block a second.
    const blockPx = 120.0;
    const viewportPx = 800.0;
    const blocks = 810;
    const seconds = 9 * 3600;
    for (final reduced in [false, true]) {
      test('reduced motion $reduced', () {
        var offset = 0.0;
        final times = <Duration>[];
        var scrolls = 0;
        final policy = AutoScrollPolicy(now: () => clock);
        for (var s = 0; s < seconds; s++) {
          clock = Duration(seconds: s);
          final pos = s * blocks / seconds;
          final block = pos.floor();
          final f = pos - block;
          final y = (pos * blockPx - offset) / viewportPx;
          final inView =
              (block + 1) * blockPx > offset &&
              block * blockPx < offset + viewportPx;
          final c = policy.sample(
            following: true,
            position: at(block, f: f),
            viewport: ViewportFacts(markerFraction: y, blockInView: inView),
            reducedMotion: reduced,
          );
          if (c != null) {
            scrolls++;
            times.add(clock);
            offset =
                (c.block + c.blockFraction) * blockPx -
                kAutoScrollAnchor * viewportPx;
            policy.scrollFinished(c.id);
          }
        }
        // each scroll advances the place from 0.30 to 0.65 of the viewport
        const screenfuls =
            blocks *
            blockPx /
            ((kAutoScrollZoneBottom - kAutoScrollAnchor) * viewportPx);
        expect(scrolls, inInclusiveRange(screenfuls * 0.9, screenfuls * 1.15));
        for (var i = 1; i < times.length; i++) {
          expect(
            times[i] - times[i - 1],
            greaterThanOrEqualTo(kAutoScrollMinInterval),
          );
        }
        // ignore: avoid_print
        print(
          '9 h chapter: $scrolls scrolls (about ${screenfuls.round()} '
          'screenfuls)',
        );
      });
    }
  });

  test('property: never while free, never within 2 s except a re-follow', () {
    final rnd = Random(320);
    for (var run = 0; run < 200; run++) {
      clock = Duration.zero;
      final p = AutoScrollPolicy(now: () => clock);
      Duration? last;
      var block = 20;
      var following = true;
      int? inFlight;
      for (var step = 0; step < 300; step++) {
        clock += Duration(milliseconds: 200 + rnd.nextInt(2500));
        final r = rnd.nextInt(100);
        if (r < 8) following = !following;
        if (r >= 8 && r < 12) p.refollowed();
        if (r >= 12 && r < 18) block = max(0, block + rnd.nextInt(60) - 30);
        if (r >= 18 && r < 22 && inFlight != null) {
          p.scrollInterrupted(inFlight);
          inFlight = null;
        }
        if (r >= 22 && r < 26) p.followJumpLanded(atEstimate: rnd.nextBool());
        if (r >= 26 && r < 40 && inFlight != null) {
          p.scrollFinished(inFlight);
          inFlight = null;
        }
        final m = rnd.nextDouble() * 1.6 - 0.3;
        final c = p.sample(
          following: following,
          position: rnd.nextInt(30) == 0
              ? null
              : at(block, chapter: block ~/ 40),
          startOnlyChapter: rnd.nextInt(10) == 0 ? 1 : null,
          viewport: rnd.nextInt(20) == 0
              ? const ViewportFacts.notLaidOut()
              : ViewportFacts(markerFraction: m, blockInView: m >= 0 && m <= 1),
          jumpInFlight: rnd.nextInt(10) == 0,
          reducedMotion: rnd.nextBool(),
        );
        if (c == null) continue;
        expect(following, isTrue, reason: 'a command while free');
        if (c.reason != AutoScrollReason.refollow && last != null) {
          expect(
            clock - last,
            greaterThanOrEqualTo(kAutoScrollMinInterval),
            reason: '$c',
          );
        }
        last = clock;
        inFlight = c.id;
      }
    }
  });
}
