// The gap check over chapter lengths (add-companion-texts task 3.31): real
// numbers from the study, what it leaves alone, what it skips, and how the
// matcher offers, applies and remembers.
@Timeout(Duration(seconds: 30))
library;

import 'package:drift/drift.dart' show Value;
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../support/companion_link_world.dart';
import '../../support/length_shift_support.dart';

const _book = 'book-dracula';

void main() {
  group('real books of the study', () {
    // The gains are those the study's own script gives for the same numbers.
    void expectFound(ShiftCase c, int at, double gain) {
      final r = c.measure()!;
      expect((r.audio, r.text), (at, at));
      expect(r.gain, closeTo(gain, 0.001));
      expect(r.isClear, isTrue);
      expect(c.find(), isNotNull);
    }

    test('a text chapter without its own number, like 5.5', () {
      expectFound(ShiftCase.half(secretGarden, 6), 6, 49.0504);
      expectFound(ShiftCase.half(secretGarden, 23), 23, 11.8146);
      expectFound(ShiftCase.half(scarletLetter, 12), 12, 19.2492);
      expectFound(ShiftCase.half(treasureIsland, 17), 17, 22.2332);
    });

    test('a short interlude', () {
      expectFound(
        ShiftCase.interlude(secretGarden, 13, seconds: 291, words: 677),
        13,
        39.3603,
      );
      expectFound(
        ShiftCase.interlude(scarletLetter, 6, seconds: 322, words: 788),
        6,
        36.2670,
      );
      expectFound(
        ShiftCase.interlude(treasureIsland, 8, seconds: 210, words: 496),
        8,
        34.1534,
      );
    });

    test('the correction it names puts every chapter right', () {
      final c = ShiftCase.half(secretGarden, 6);
      final s = c.find()!;
      final rows = correctMatch(c.stored(), s.audio, s.text);
      expect(rows.map((r) => r.text), [for (var i = 0; i < 27; i++) i]);
    });

    test('correct books are left alone', () {
      for (final book in [secretGarden, scarletLetter, treasureIsland]) {
        expect(ShiftCase.right(book).measure(), isNull, reason: 'no gap');
      }
      for (final (book, at, words, gain) in [
        (secretGarden, 13, 677, -38.5436),
        (scarletLetter, 12, 788, -17.0064),
        (treasureIsland, 30, 496, -6.1416),
      ]) {
        final c = ShiftCase.unread(book, at, words: words);
        expect(c.measure()!.gain, closeTo(gain, 0.001), reason: book.title);
        expect(c.find(), isNull);
      }
    });

    test('too little after the gap: quiet, not wrong', () {
      final c = ShiftCase.half(treasureIsland, 30);
      expect(c.measure()!.gain, closeTo(1.1307, 0.001));
      expect(c.find(), isNull);
    });

    test('an unknown extra audio section at the end gives no free points', () {
      final c = ShiftCase.unread(treasureIsland, 30, words: 496);
      c.audioTitles.add('Chapter 35');
      c.seconds.add(700);
      expect(c.measure()!.gain, lessThan(0));
    });
  });

  group('skipped', () {
    ShiftCase shifted() => ShiftCase.half(secretGarden, 3);

    test('the book itself is found', () => expect(shifted().find(), isNotNull));

    test('fewer than 8 matched chapters', () {
      expect((shifted()..cutAudio(8)).measure(), isNotNull);
      expect((shifted()..cutAudio(7)).measure(), isNull);
    });

    test('a title that is a range, on either side', () {
      final audio = shifted()..audioTitles[20] = 'Chapters 21-23';
      expect(audio.measure(), isNull);
      final text = shifted()..textTitles[20] = 'Chapters 20 to 22';
      expect(text.measure(), isNull);
    });

    test('a match set by the user, "No match" too', () {
      expect(shifted().find(manual: {0: 0}), isNull);
      expect(shifted().find(manual: {26: null}), isNull);
    });

    test('an audio chapter of unknown length', () {
      expect((shifted()..seconds[9] = null).measure(), isNull);
      expect((shifted()..seconds[9] = 0).measure(), isNull);
    });

    test('no word counts', () {
      final none = shifted();
      none.words = [];
      expect(none.measure(), isNull);
      final zero = shifted();
      zero.words = List.filled(zero.words.length, 0);
      expect(zero.measure(), isNull);
    });

    test('lengths that vary too much', () {
      final c = shifted();
      for (var i = 0; i < c.seconds.length; i++) {
        c.seconds[i] = c.seconds[i]! * [1.8, 1.0, 0.5][i % 3];
      }
      expect(c.measure()!.spread, greaterThan(kShiftMaxSpread));
      expect(c.find(), isNull);
      LengthShift at(double gain, double spread) =>
          LengthShift(audio: 0, text: 0, gain: gain, spread: spread);
      expect(at(8.1, 0.25).isClear, isTrue);
      expect(at(8.1, 0.26).isClear, isFalse);
      expect(at(8, 0.1).isClear, isFalse);
    });
  });

  group('a text with other chapters in the gap', () {
    test('a part heading beside the half chapter is not taken for it', () {
      final c = ShiftCase.half(secretGarden, 6);
      c.textTitles.insert(7, 'PART TWO');
      c.words.insert(7, 2);
      final s = c.find()!;
      expect((s.audio, s.text), (6, 6));
    });

    test('a text chapter with no words gives nobody points', () {
      final c = ShiftCase.half(secretGarden, 6)..words[20] = 0;
      expect(c.find()!.audio, 6);
    });
  });

  group('the matcher', () {
    late CompanionLinkWorld w;
    late ShiftAudio audio;
    late ShiftText text;

    ChapterMatcher matcher() => ChapterMatcher(
      database: w.db,
      audio: AudioChapterSource(audio),
      texts: text,
      words: text,
    );

    Future<void> insertText(String id) => w.db
        .into(w.db.companionTexts)
        .insert(
          CompanionTextsCompanion.insert(
            id: id,
            bookId: const Value(_book),
            format: 'epub',
            title: 'T',
            sourceKind: 'device',
            size: 1,
            sha256: 'x',
            convertedVersion: 1,
            importedAt: DateTime.utc(2026, 1, 1),
          ),
        );

    setUp(() async {
      w = CompanionLinkWorld.create();
      final c = ShiftCase.half(secretGarden, 6);
      audio = ShiftAudio(c);
      text = ShiftText(c);
      await w.addBook('Dracula');
      await insertText('t1');
    });
    tearDown(() => w.dispose());

    test('offers the correction and moves nothing by itself', () async {
      final m = matcher();
      final before = (await m.ensure(_book)).snapshot!.rows;
      final s = (await m.shiftSuggestion(_book))!;
      expect((s.audio, s.text), (6, 6));
      expect((await m.snapshot(_book))!.rows, before);
      expect(before[6].text, 7);
    });

    test('nothing before the matches exist or without a text', () async {
      final m = matcher();
      expect(await m.shiftSuggestion(_book), isNull);
      await m.ensure(_book);
      await w.db.customStatement('DELETE FROM companion_texts');
      expect(await m.shiftSuggestion(_book), isNull);
    });

    test(
      'nothing without stored word counts, or a file of unknown length',
      () async {
        final m = matcher();
        await m.ensure(_book);
        text.noWords = true;
        expect(await m.shiftSuggestion(_book), isNull);
        text.noWords = false;
        audio.book.seconds[9] = null;
        await m.ensure(_book);
        expect(await m.shiftSuggestion(_book), isNull);
      },
    );

    test('the same question again reads no word counts', () async {
      final m = matcher();
      await m.ensure(_book);
      final first = await m.shiftSuggestion(_book);
      expect(await m.shiftSuggestion(_book), first);
      expect(text.wordReads, 1);
      audio.book.seconds[9] = audio.book.seconds[9]! + 1;
      await m.shiftSuggestion(_book);
      expect(text.wordReads, 2);
    });

    test('apply is an ordinary correction; Undo takes it back', () async {
      final m = matcher();
      final before = (await m.ensure(_book)).snapshot!.rows;
      final s = (await m.shiftSuggestion(_book))!;
      final edit = await m.applyShift(_book, s);
      expect(edit.audio, 6);
      expect(edit.movedLater, 20);
      expect(edit.snapshot.rows.map((r) => r.text), [
        for (var i = 0; i < 27; i++) i,
      ]);
      expect(edit.snapshot.rows.where((r) => r.manual).map((r) => r.audio), [
        6,
      ]);
      expect(await m.shiftSuggestion(_book), isNull, reason: 'a manual row');
      expect((await m.undo(_book, edit.undo)).rows, before);
      expect(await m.shiftSuggestion(_book), s);
    });

    test('a suggestion for other matches is refused', () async {
      final m = matcher();
      await m.ensure(_book);
      final s = (await m.shiftSuggestion(_book))!;
      await m.setNoMatch(_book, 0);
      await expectLater(
        m.applyShift(_book, s),
        throwsA(
          isA<MatchEditException>().having(
            (e) => e.problem,
            'problem',
            MatchEditProblem.suggestionExpired,
          ),
        ),
      );
    });

    test('a refusal survives a restart, an edit with Undo, a reset and a '
        're-match; the rows stay', () async {
      var m = matcher();
      final before = (await m.ensure(_book)).snapshot!.rows;
      await m.dismissShift(_book);
      expect(await m.shiftSuggestion(_book), isNull);
      m = matcher();
      expect((await m.ensure(_book)).status, MatchStatus.unchanged);
      expect((await m.snapshot(_book))!.rows, before);
      expect(await m.shiftSuggestion(_book), isNull);

      final edit = await m.setNoMatch(_book, 0);
      await m.undo(_book, edit.undo);
      expect(await m.shiftSuggestion(_book), isNull);
      await m.resetToAutomatic(_book);
      expect(await m.shiftSuggestion(_book), isNull);

      audio.book.audioTitles[26] = 'Chapter 27: The End';
      expect((await m.ensure(_book)).status, MatchStatus.rematched);
      expect(await m.shiftSuggestion(_book), isNull);
    });

    test('another text starts fresh', () async {
      final m = matcher();
      await m.ensure(_book);
      await m.dismissShift(_book);
      await w.db.transaction(() async {
        await w.db.customStatement('DELETE FROM companion_texts');
        await w.db.dropBookDerivedData(_book);
        await insertText('t2');
      });
      await m.ensure(_book);
      expect(await m.shiftSuggestion(_book), isNotNull);
    });
  });

  test('500 chapters with 10 left out of the numbers stay cheap', () {
    final audio = [for (var i = 1; i <= 500; i++) 'Chapter $i'];
    final text = <String>[];
    final words = <int>[];
    var n = 0;
    for (var i = 0; i < 500; i++) {
      if (i % 50 == 25) {
        text.add('Interlude');
        words.add(900);
      }
      text.add('Chapter ${++n}: The Storm of $i');
      words.add(1500 + (i * 7919) % 5000);
    }
    final c = ShiftCase(
      audio,
      [for (var i = 0; i < 500; i++) words[i] / 2.6 + 20],
      text,
      words,
    );
    final stored = c.stored();
    final watch = Stopwatch()..start();
    final r = measureLengthShift(
      stored: stored,
      audioLengths: c.lengths,
      textWords: words,
    );
    expect(r, isNotNull);
    // About 10 ms on a Mac; loose, because the gate loads the machine.
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });
}
