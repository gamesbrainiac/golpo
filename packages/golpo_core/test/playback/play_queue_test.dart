import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  test('add, move, remove, take and clear keep order', () {
    final q = PlayQueue();
    final seen = <List<String>>[];
    q.changes.listen(seen.add);
    expect(q.head, isNull);
    q
      ..add('a')
      ..add('b')
      ..add('c')
      ..add('a'); // duplicate ignored
    expect(q.ids, ['a', 'b', 'c']);
    q.move(2, 0);
    expect(q.ids, ['c', 'a', 'b']);
    q.remove('a');
    expect(q.takeNext(), 'c');
    expect(q.head, 'b');
    q.clear();
    expect(q.isEmpty, isTrue);
    expect(q.takeNext(), isNull);
    expect(() => q.move(0, 1), throwsRangeError);
    expect(seen.last, isEmpty);
  });
}
