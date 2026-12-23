@Timeout(Duration(seconds: 30))
library;

import 'dart:math' as math;

import 'package:golpo_core/golpo_core.dart' show countWords;
import 'package:test/test.dart';

import 'estimate_book_fixture.dart';

List<Map<String, Object?>> _list(Object? v) =>
    (v! as List<Object?>).cast<Map<String, Object?>>();

void main() {
  final manifest = loadEstimateBookManifest();
  final audio = _list(manifest['audio']);
  final text = _list(manifest['text']);
  Map<String, Object?> chapter(int index) =>
      text.firstWhere((t) => t['index'] == index);

  group('word counts', () {
    for (final c in text) {
      test('${c['title']}: block, counted and raw counts match the text', () {
        final blocks = estimateBookBlocks(c);
        for (final b in blocks) {
          expect(countWords(b.text), b.declaredWords);
        }
        final raw = blocks.fold<int>(0, (n, b) => n + b.declaredWords);
        final counted = blocks
            .where((b) => b.kind == 'story')
            .fold<int>(0, (n, b) => n + b.declaredWords);
        expect(raw, c['rawWords']);
        expect(counted, c['countedWords']);
      });
    }
  });

  group('shape of the book', () {
    test('has the cases the estimate scenarios need', () {
      final front = [
        for (final c in text)
          if (estimateBookBlocks(c).any((b) => b.kind == 'front')) c['index'],
      ];
      expect(front, [1], reason: 'one chapter with front matter blocks');
      expect(
        [
          for (final a in audio)
            if (a['text'] == null) a['index'],
        ],
        [0],
        reason: 'one unmatched audio chapter',
      );
      final matched = {for (final a in audio) a['text']};
      expect(
        [
          for (final c in text)
            if (!matched.contains(c['index'])) c['index'],
        ],
        [5],
        reason: 'one unmatched text chapter',
      );
      final short = chapter(3);
      final shortAudio = audio.firstWhere((a) => a['text'] == 3);
      expect(shortAudio['durationMs']! as int, lessThan(30000));
      expect(short['countedWords']! as int, lessThan(100));
      expect(chapter(4)['countedWords'], 100000);
      expect(chapter(2)['countedWords'], 4000);
    });

    test('audio chapters are matched in order to existing text chapters', () {
      final matched = [
        for (final a in audio)
          if (a['text'] != null) a['text']! as int,
      ];
      expect(matched, [...matched]..sort());
      for (final t in matched) {
        expect(text.map((c) => c['index']), contains(t));
      }
    });
  });

  group('probes', () {
    for (final p in _list(manifest['probes'])) {
      test(p['name']! as String, () {
        final a = audio.firstWhere((a) => a['index'] == p['audioChapter']);
        final duration = a['durationMs']! as int;
        final at = p['atMs']! as int;
        expect(at, inInclusiveRange(0, duration - 1));
        final blocks = estimateBookBlocks(chapter(a['text']! as int));
        if (p['expectedWord'] == null) {
          expect(p['expectedBlock'], 0);
          return;
        }
        final counted = blocks
            .where((b) => b.kind == 'story')
            .fold<int>(0, (n, b) => n + b.declaredWords);
        // The manifest's wordRule: max(1, ceil(fraction * counted words)).
        final word = math.max(1, (at * counted + duration - 1) ~/ duration);
        expect(word, p['expectedWord']);
        var seen = 0;
        var block = -1;
        for (var i = 0; i < blocks.length; i++) {
          if (blocks[i].kind != 'story') continue;
          seen += blocks[i].declaredWords;
          if (seen >= word) {
            block = i;
            break;
          }
        }
        expect(block, p['expectedBlock']);
      });
    }
  });
}
