// The audiobook of the journey "listening": two chapters of a made-up story,
// each a WAV file that begins with silence, as an audiobook does with music or
// an announcement. The estimate knows nothing of that silence, so it is some
// paragraphs ahead of the narrator, and only listening can put it right.
//
// On an iPhone simulator the sound is a voice of the Mac that reads the story
// (tools/e2e-ios/speech.mjs makes it for the run; it is never committed).
// Elsewhere it is silence of the same kind.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

const _fixtures = '../packages/golpo_core/test/fixtures/listening';

/// How long nothing is said at the start of each file.
const leadIn = Duration(seconds: 35);

/// The story as the text file that is linked.
File get storyFile => File('$_fixtures/journey.txt');

/// Whether the run was started with `SPEECH_DATA=1`: tools/e2e-ios/speech.mjs
/// then puts this file into the fixtures.
bool get wantsSpeechData => File('$_fixtures/speech-data').existsSync();

/// One chapter: its words, and when they are said.
final class NarratedChapter {
  NarratedChapter._(this.index, this.blocks, this._voice)
    : words = [for (final b in blocks) ...b.split(RegExp(r'\s+'))];

  /// Its place in the audiobook and in the text.
  final int index;

  /// The heading and the paragraphs.
  final List<String> blocks;

  /// Every word of [blocks].
  final List<String> words;

  /// The sound of the voice, or null where nobody reads.
  final _Sound? _voice;

  String get title => blocks.first;

  String get fileName => 'part-${index + 1}.wav';

  /// Whether a voice is in the file, not only silence.
  bool get isSpoken => _voice != null;

  /// How long the voice reads; without one, 170 words a minute.
  Duration get _reading =>
      _voice?.length ?? Duration(milliseconds: words.length * 60000 ~/ 170);

  Duration get length => leadIn + _reading;

  double get _msPerWord => _reading.inMilliseconds / words.length;

  /// How many words are said when the file is at [position]. A voice does not
  /// read every word equally fast: with one this is right to a few words.
  int wordsSaidAt(Duration position) =>
      ((position - leadIn).inMilliseconds / _msPerWord).floor().clamp(
        0,
        words.length,
      );

  /// The block the narrator is in at [position].
  int blockAt(Duration position) {
    var before = 0;
    final said = wordsSaidAt(position);
    for (var b = 0; b < blocks.length; b++) {
      before += blocks[b].split(RegExp(r'\s+')).length;
      if (said < before) return b;
    }
    return blocks.length - 1;
  }

  /// A moment in the first half of paragraph [block], far from both its ends.
  Duration inside(int block) {
    int count(String text) => text.split(RegExp(r'\s+')).length;
    final before = blocks.take(block).fold(0, (n, b) => n + count(b));
    final word = before + count(blocks[block]) * 0.4;
    return leadIn + Duration(milliseconds: (word * _msPerWord).round());
  }

  /// What a recogniser hears in the file from [start] to [end]: the words that
  /// are said completely, with their times in the window.
  List<RecognisedWord> heard(Duration start, Duration end) {
    final from = (start - leadIn).inMilliseconds;
    final to = (end - leadIn).inMilliseconds;
    return [
      for (var i = 0; i < words.length; i++)
        if (i * _msPerWord >= from && (i + 1) * _msPerWord <= to)
          RecognisedWord(
            words[i],
            startMs: (i * _msPerWord).round() - from,
            endMs: ((i + 1) * _msPerWord).round() - from,
          ),
    ];
  }

  /// The chapter as the search reads it.
  TextChapter get text => TextChapter(
    id: 'c$index',
    title: title,
    blocks: [
      HeadingBlock(1, [TextRun(title)]),
      for (final p in blocks.skip(1)) ParagraphBlock([TextRun(p)]),
    ],
  );

  /// Writes the audio file into [folder].
  File writeAudio(Directory folder) {
    const usual = 16000;
    final rate = _voice?.rate ?? usual;
    Uint8List silence(Duration d) =>
        Uint8List(d.inMilliseconds * rate ~/ 1000 * 2);
    return File('${folder.path}/$fileName')..writeAsBytesSync(
      _wav(rate, [silence(leadIn), _voice?.samples ?? silence(_reading)]),
    );
  }
}

/// The paragraphs, as (chapter, block), the narrator was in at some moment from
/// [from] to [to] of the audiobook, whose chapters are [story] one after the
/// other. A book that plays on while something is waited for has moved through
/// all of them, and a comparison that comes late may meet any (LOC-613).
Set<(int, int)> narratorsBetween(
  List<NarratedChapter> story,
  Duration from,
  Duration to,
) {
  if (to < from) throw ArgumentError('the audio went back: $to before $from');
  final found = <(int, int)>{};
  var start = Duration.zero;
  for (final chapter in story) {
    final end = start + chapter.length;
    if (to >= start && from < end) {
      Duration inside(Duration at) {
        final local = at - start;
        return local < Duration.zero
            ? Duration.zero
            : local > chapter.length
            ? chapter.length
            : local;
      }

      final first = chapter.blockAt(inside(from));
      final last = chapter.blockAt(inside(to));
      for (var block = first; block <= last; block++) {
        found.add((chapter.index, block));
      }
    }
    start = end;
  }
  return found;
}

/// The story's chapters, with the voice when the run has one.
List<NarratedChapter> narratedStory() {
  final chapters = <List<String>>[];
  for (final block in storyFile.readAsStringSync().trim().split('\n\n')) {
    if (block.startsWith('Chapter ')) chapters.add([]);
    chapters.last.add(block);
  }
  return [
    for (final (i, blocks) in chapters.indexed)
      NarratedChapter._(
        i,
        blocks,
        _Sound.read(File('$_fixtures/speech-${i + 1}.wav')),
      ),
  ];
}

/// The samples of a WAV file with 16 bit and one channel.
final class _Sound {
  const _Sound(this.rate, this.samples);

  final int rate;
  final Uint8List samples;

  Duration get length =>
      Duration(milliseconds: samples.length ~/ 2 * 1000 ~/ rate);

  static _Sound? read(File file) {
    if (!file.existsSync()) return null;
    final bytes = file.readAsBytesSync();
    final data = ByteData.sublistView(bytes);
    var rate = 0;
    for (var at = 12; at + 8 <= bytes.length;) {
      final name = String.fromCharCodes(bytes, at, at + 4);
      final size = data.getUint32(at + 4, Endian.little);
      if (name == 'fmt ') {
        if (data.getUint16(at + 10, Endian.little) != 1 ||
            data.getUint16(at + 22, Endian.little) != 16) {
          throw const FormatException('the voice is not 16 bit, one channel');
        }
        rate = data.getUint32(at + 12, Endian.little);
      } else if (name == 'data') {
        final end = at + 8 + size;
        return _Sound(
          rate,
          Uint8List.sublistView(bytes, at + 8, end.clamp(0, bytes.length)),
        );
      }
      at += 8 + size + size % 2;
    }
    throw const FormatException('the voice is not a WAV file');
  }
}

Uint8List _wav(int rate, List<Uint8List> parts) {
  final size = parts.fold(0, (n, p) => n + p.length);
  final head = ByteData(44);
  void name(int at, String s) {
    for (var i = 0; i < 4; i++) {
      head.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  name(0, 'RIFF');
  head.setUint32(4, 36 + size, Endian.little);
  name(8, 'WAVE');
  name(12, 'fmt ');
  head
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  name(36, 'data');
  head.setUint32(40, size, Endian.little);
  final out = BytesBuilder(copy: false)..add(head.buffer.asUint8List());
  parts.forEach(out.add);
  return out.takeBytes();
}
