@Timeout(Duration(seconds: 30))
library;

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

  group('queryLetters', () {
    test('counts what a person sees, without spaces', () {
      expect(queryLetters('It'), 2);
      expect(queryLetters('a b'), 2);
      expect(queryLetters('1984'), 4);
      expect(queryLetters('e\u0301te\u0301'), 3);
      expect(queryLetters('\u{1F468}\u200D\u{1F469}\u200D\u{1F467}'), 1);
      // The flag of Bangladesh: two code points.
      expect(queryLetters('\u{1F1E7}\u{1F1E9}'), 1);
      // Bengali "ki" and "golpo": vowel signs and the virama are no letters.
      expect(queryLetters('\u0995\u09BF'), 1);
      expect(queryLetters('\u0997\u09B2\u09CD\u09AA'), 3);
      expect(queryLetters(''), 0);
    });

    test('plugins are asked by themselves from 3 letters on', () {
      expect(asksPluginsByItself('It'), isFalse);
      expect(asksPluginsByItself('a b'), isFalse);
      expect(asksPluginsByItself('Ita'), isTrue);
    });
  });

  group('typing', () {
    List<PluginsAsked> asked() => events.whereType<PluginsAsked>().toList();

    test('the library is due 300 ms after the last keystroke, plugins 2 s', () {
      for (final t in ['dr', 'dra', 'drac', 'dracu']) {
        controller.onChanged(t);
        ms(100);
      }
      ms(199);
      expect(events, isEmpty);
      ms(1);
      expect(issued().single.text, 'dracu');
      expect(issued().single.asksPlugins, isFalse);
      ms(1699);
      expect(asked(), isEmpty);
      ms(1);
      expect(asked().single.generation, issued().single.generation);
      expect(asked().single.reason, PluginAskReason.pause);
      ms(60000);
      expect(events, hasLength(2));
      expect(clock.pendingTimers, 0);
    });

    test('every keystroke starts the wait for plugins again', () {
      controller.onChanged('dracul');
      ms(1900);
      controller.onChanged('dracula');
      ms(1900);
      expect(issued().map((e) => e.text), ['dracul', 'dracula']);
      expect(asked(), isEmpty);
      ms(100);
      expect(asked().single.generation, 2);
    });

    test('a space at the end starts the wait again, not the query', () {
      controller.onChanged('dracula');
      ms(1900);
      controller.onChanged('dracula ');
      ms(1900);
      expect(asked(), isEmpty);
      ms(100);
      expect(asked(), hasLength(1));
      expect(issued(), hasLength(1));
    });

    test('2 letters never ask plugins by themselves', () {
      controller.onChanged('It');
      ms(60000);
      expect(issued().single.asksPlugins, isFalse);
      expect(asked(), isEmpty);
      controller.submit('It');
      expect(asked().single.reason, PluginAskReason.submit);
    });

    test('a first query below the floor emits nothing', () {
      controller.onChanged('d');
      ms(3000);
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
      ms(3000);
      expect(events, hasLength(2), reason: 'already cleared');
    });

    test('an unchanged query is neither issued nor asked again', () {
      controller.onChanged('dracula');
      ms(2000);
      controller.onChanged('dracu');
      ms(100);
      controller.onChanged('  dracula ');
      ms(5000);
      expect(issued(), hasLength(1));
      expect(asked(), hasLength(1));
    });
  });

  group('submit', () {
    test('asks everything at once and no wait asks a second time', () {
      controller.onChanged('dracula');
      ms(100);
      controller.submit('dracula');
      expect(issued().single.text, 'dracula');
      expect(issued().single.asksPlugins, isTrue);
      ms(5000);
      expect(events, hasLength(1));
      expect(clock.pendingTimers, 0);
    });

    test('of the query the library already answered keeps its generation', () {
      controller.onChanged('dracula');
      ms(1000);
      controller.submit('dracula');
      ms(5000);
      expect(issued(), hasLength(1));
      expect(issued().single.cancel.isCancelled, isFalse);
      final asked = events.last as PluginsAsked;
      expect((asked.generation, asked.reason), (1, PluginAskReason.submit));
      expect(events, hasLength(2));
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

  group('refresh', () {
    test('asks for the shown query and drops the pending wait', () {
      controller.onChanged('dracula');
      ms(1000);
      controller.refresh('dracula');
      ms(5000);
      expect((events.last as PluginsAsked).reason, PluginAskReason.refresh);
      expect(events, hasLength(2));
    });

    test('of a text not issued yet submits it', () {
      controller.submit('drac');
      controller.refresh('dracula');
      expect(issued().last.text, 'dracula');
      expect(issued().last.asksPlugins, isTrue);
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
      controller
        ..submit('dracula')
        ..refresh('dracula');
      ms(5000);
      expect(events, isEmpty);
    });
  });
}
