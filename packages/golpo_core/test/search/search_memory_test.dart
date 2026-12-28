@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

const _store = SearchSource.plugin(id: 'store', displayName: 'Store');

SearchMemoryKey _key(String query, {String source = 'store', String v = '1'}) =>
    (query: query, sourceId: source, revision: v);

RememberedSection _rows(int count, {String? nextPage}) => RememberedSection([
  for (var i = 0; i < count; i++)
    SearchResultVm(source: _store, itemId: '$i', title: 'Book $i'),
], nextPage: nextPage);

void main() {
  late FakeClock clock;
  late SearchMemory memory;

  setUp(() {
    clock = FakeClock();
    memory = SearchMemory(clock: clock);
  });

  void put(SearchMemoryKey key, {int rows = 1, String plugin = 'store'}) =>
      memory.remember(key, plugin, _rows(rows), memory.stampOf(plugin));

  test('an answer is kept for 10 minutes and not longer', () {
    put(_key('dracula'));
    clock.advance(const Duration(minutes: 9, seconds: 59));
    expect(memory.recall(_key('dracula')), isNotNull);
    clock.advance(const Duration(seconds: 1));
    expect(memory.recall(_key('dracula')), isNull);
    expect(memory.length, 0);
  });

  test('a later page does not make an answer younger', () {
    put(_key('dracula'));
    clock.advance(const Duration(minutes: 9));
    memory.extend(
      _key('dracula'),
      'store',
      _rows(2, nextPage: 'p3'),
      memory.stampOf('store'),
    );
    expect(memory.recall(_key('dracula'))!.rows, hasLength(2));
    expect(memory.recall(_key('dracula'))!.nextPage, 'p3');
    clock.advance(const Duration(minutes: 1));
    expect(memory.recall(_key('dracula')), isNull);
  });

  test('a later page of a forgotten answer is not kept', () {
    memory.extend(_key('x'), 'store', _rows(1), memory.stampOf('store'));
    expect(memory.length, 0);
  });

  test('query, source and version each have their own answer', () {
    put(_key('dracula'));
    expect(memory.holds(_key('Dracula')), isFalse);
    expect(memory.holds(_key('dracula', source: 'store#texts')), isFalse);
    expect(memory.holds(_key('dracula', v: '2')), isFalse);
    expect(memory.holds(_key('dracula')), isTrue);
  });

  test('a changed plugin loses its answers and those on their way', () {
    put(_key('dracula'));
    put(_key('emma', source: 'other'), plugin: 'other');
    final before = memory.stampOf('store');
    memory.forgetPlugin('store');
    expect(memory.holds(_key('dracula')), isFalse);
    expect(memory.holds(_key('emma', source: 'other')), isTrue);
    memory.remember(_key('dracula'), 'store', _rows(1), before);
    expect(memory.holds(_key('dracula')), isFalse);
  });

  test('clear forgets everything, also what is on its way', () {
    put(_key('dracula'));
    final before = memory.stampOf('store');
    memory.clear();
    memory.remember(_key('emma'), 'store', _rows(1), before);
    expect(memory.length, 0);
  });

  test('the least recently used go first, by sections and by rows', () {
    memory = SearchMemory(clock: clock, maxSections: 2, maxRows: 10);
    put(_key('a'));
    put(_key('b'));
    memory.recall(_key('a'));
    put(_key('c'));
    expect(memory.holds(_key('a')), isTrue);
    expect(memory.holds(_key('b')), isFalse);
    put(_key('d'), rows: 10);
    expect(memory.length, 1);
    expect(memory.holds(_key('d')), isTrue);
  });
}
