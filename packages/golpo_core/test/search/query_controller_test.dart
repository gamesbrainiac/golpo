import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

void main() {
  late FakeClock clock;
  late List<QueryEvent> events;
  late QueryController controller;

  setUp(() {
    clock = FakeClock();
    events = [];
    controller = QueryController(clock: clock, listener: events.add);
  });

  void ms(int n) => clock.advance(Duration(milliseconds: n));

  List<QueryIssued> issued() => events.whereType<QueryIssued>().toList();

  group('normalizeQuery', () {
    test('trims and collapses whitespace, keeping case', () {
      expect(normalizeQuery('  Bram \t  Stoker\n'), 'Bram Stoker');
    });

    test('caps at 200 characters', () {
      expect(normalizeQuery('a' * 500), 'a' * 200);
    });

    test('never splits a surrogate pair', () {
      final text = '\u{1F600}' * 300; // 2 code units each
      final out = normalizeQuery(text);
      expect(out.runes.length, 200);
      expect(out, '\u{1F600}' * 200);
    });

    test('never splits a combining sequence or emoji ZWJ cluster', () {
      final accented = 'é' * 300;
      expect(normalizeQuery(accented), 'é' * 200);
      const family = '\u{1F468}‍\u{1F469}‍\u{1F467}';
      expect(normalizeQuery(family * 250), family * 200);
    });

    test('does not leave trailing space after the cut', () {
      expect(normalizeQuery('${'a' * 199} b'), 'a' * 199);
    });

    test('counts user-perceived characters for the floor', () {
      expect(isQueryable('d'), isFalse);
      expect(isQueryable('é'), isFalse);
      expect(isQueryable('\u{1F600}'), isFalse);
      expect(isQueryable('dr'), isTrue);
      expect(isQueryable('\u{1F600}\u{1F600}'), isTrue);
    });
  });

  group('debounce', () {
    test('several keystrokes make one emission after 300 ms', () {
      for (final t in ['dr', 'dra', 'drac', 'dracu']) {
        controller.onChanged(t);
        ms(100);
      }
      expect(events, isEmpty);
      ms(199);
      expect(events, isEmpty);
      ms(1);
      expect(issued().map((e) => e.text), ['dracu']);
    });

    test('a first query below the floor emits nothing', () {
      controller.onChanged('d');
      ms(1000);
      expect(events, isEmpty);
    });

    test('shrinking below the floor cancels the running query', () {
      controller.onChanged('dracula');
      ms(300);
      final first = issued().single;
      controller.onChanged('d');
      expect(first.cancel.isCancelled, isTrue);
      expect(events.last, isA<QueryCleared>());
      expect((events.last as QueryCleared).generation, 2);
      expect(controller.isCurrent(first.generation), isFalse);
      controller.onChanged('');
      expect(events, hasLength(2), reason: 'already cleared');
    });

    test('an unchanged normalised query does not re-emit', () {
      controller.onChanged('dracula');
      ms(300);
      controller.onChanged('  dracula ');
      ms(300);
      expect(issued(), hasLength(1));
    });

    test('typing back to the last query after a detour does not re-emit', () {
      controller.onChanged('drac');
      ms(300);
      controller.onChanged('dracu');
      ms(100);
      controller.onChanged('drac');
      ms(300);
      expect(issued(), hasLength(1));
    });
  });

  group('submit', () {
    test('emits at once and the debounce never fires a second query', () {
      controller.onChanged('dracula');
      ms(100);
      controller.submit('dracula');
      expect(issued().map((e) => e.text), ['dracula']);
      ms(1000);
      expect(issued(), hasLength(1));
      expect(clock.pendingTimers, 0);
    });

    test('re-emits an unchanged query and cancels the old token', () {
      controller.submit('dracula');
      controller.submit('dracula');
      final all = issued();
      expect(all, hasLength(2));
      expect(all[0].cancel.isCancelled, isTrue);
      expect(all[1].cancel.isCancelled, isFalse);
    });

    test('below the floor clears', () {
      controller.submit('dracula');
      controller.submit(' x ');
      expect(events.last, isA<QueryCleared>());
    });

    test('normalises the text', () {
      controller.submit('  bram   stoker ');
      expect(issued().single.text, 'bram stoker');
    });
  });

  group('generations', () {
    test('increase monotonically and only the latest is current', () {
      controller.submit('drac');
      controller.submit('dracula');
      final all = issued();
      expect(all.map((e) => e.generation), [1, 2]);
      expect(controller.isCurrent(1), isFalse);
      expect(controller.isCurrent(2), isTrue);
      expect(controller.generation, 2);
    });

    test('each token is a fresh one cancelled exactly once', () {
      controller.submit('drac');
      controller.submit('dracula');
      final all = issued();
      expect(all[0].cancel, isNot(same(all[1].cancel)));
      final fired = [0, 0];
      for (var i = 0; i < 2; i++) {
        all[i].cancel.onCancel(() => fired[i]++);
      }
      controller.submit('draculas');
      controller.dispose();
      controller.dispose();
      return Future<void>.delayed(Duration.zero).then((_) {
        expect(fired, [1, 1]);
        expect(issued().last.cancel.isCancelled, isTrue);
      });
    });
  });

  group('dispose', () {
    test('cancels the running query and the pending debounce', () {
      controller.submit('drac');
      controller.onChanged('dracula');
      controller.dispose();
      expect(issued().single.cancel.isCancelled, isTrue);
      expect(clock.pendingTimers, 0);
      ms(1000);
      expect(issued(), hasLength(1));
      expect(controller.isCurrent(1), isFalse);
    });

    test('emits nothing afterwards', () {
      controller.dispose();
      controller.onChanged('dracula');
      controller.submit('dracula');
      ms(1000);
      expect(events, isEmpty);
    });
  });
}
