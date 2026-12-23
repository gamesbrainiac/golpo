/// Loader for the synthetic fixture book of the estimated-position scenarios:
/// `test/fixtures/chapter_matching/estimate-book/manifest.json`. The manifest
/// states per-chapter and per-block word counts and the audio chapter
/// durations; [estimateBookBlocks] rebuilds the text so a test can check them.
library;

import 'dart:convert';
import 'dart:io';

import '../bdd/runner.dart' show findRepoRoot;

/// One block of a fixture text chapter.
final class EstimateBlock {
  const EstimateBlock(this.kind, this.declaredWords, this.text);

  /// `front`, `story` or `back`.
  final String kind;

  /// The word count the manifest states for this block.
  final int declaredWords;

  /// The block's text.
  final String text;
}

/// The decoded manifest.
Map<String, Object?> loadEstimateBookManifest() {
  final file = File(
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/'
    'chapter_matching/estimate-book/manifest.json',
  );
  return jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
}

/// Words by splitting on whitespace. The companion word counter of task
/// TXT-316 does not exist yet; the fixture test uses this plain count and
/// should switch to the real counter when it lands.
int plainWordCount(String text) =>
    text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;

/// The blocks of the text chapter [chapter] (a manifest `text` entry), runs
/// expanded and generated text built.
List<EstimateBlock> estimateBookBlocks(Map<String, Object?> chapter) {
  final blocks = <EstimateBlock>[];
  for (final entry
      in (chapter['blocks']! as List<Object?>).cast<Map<String, Object?>>()) {
    final words = entry['words']! as int;
    final text =
        entry['text'] as String? ??
        [for (var i = 1; i <= words; i++) '${entry['generate']}$i'].join(' ');
    for (var n = 0; n < (entry['repeat'] as int? ?? 1); n++) {
      blocks.add(EstimateBlock(entry['kind']! as String, words, text));
    }
  }
  return blocks;
}
