/// Fuzz test of the parsers that read untrusted book files: EPUB (archive
/// guard, package reader, XHTML and CSS converters, image extraction), MOBI
/// and KF8, and plain text (add-companion-texts task 2.21).
///
/// Excluded from the normal run and from `make check`: `tools/test.sh` passes
/// `-x fuzz`. Run it with
///
///     cd packages/golpo_core
///     fvm dart test test/fuzz/text_formats_fuzz_test.dart --tags fuzz
///
/// (10,000 cases, seeds 1 to 10000), or for a time budget with fresh seeds
/// from the repository root: `make fuzz [FUZZ_MINUTES=15]`. A failing case
/// prints its seed; `FUZZ_SEED=<n>` replays exactly that case, and its input
/// is saved under `build/fuzz/` (never committed). The environment variables
/// are described in `fuzz_support.dart`.
///
/// Every case goes through the worker half of the real ingest pipeline
/// (`runTextPrepareJob`: copy, sniff, archive guard, DRM check or decoding,
/// the production converter, the cache) over a real temporary directory. A
/// fixed share of the cases goes to each format (EPUB 8 of 20, MOBI 7 of 20,
/// TXT 5 of 20, by seed), so one format cannot starve the others. The case is
/// built from its seed only.
///
/// For every case: the pipeline accepts (the book is read back and checked
/// without the parsers' limit code: chapter count, text size, block, span and
/// link counts, nesting, link targets, images, no planted script or handler
/// content) or refuses with a `TextRefusal`; a converter that throws, a
/// caught internal error reported as a refusal, a case over 30 seconds, a
/// refusal of a book the rules accept, an acceptance of a file the rules
/// refuse, a write outside the case directory or resident memory over 3 GiB
/// fails the run.
@Tags(['fuzz'])
library;

import 'dart:io';
import 'dart:math';

import 'package:test/test.dart';

import 'fuzz_support.dart';
import 'text_epub_fuzz_cases.dart';
import 'text_fuzz_checks.dart';
import 'text_fuzz_common.dart';
import 'text_mobi_fuzz_cases.dart';
import 'text_txt_fuzz_cases.dart';

const _name = 'text-formats';

/// The format of seed [seed]: a fixed share of every 20 consecutive seeds.
String formatOf(int seed) {
  final k = seed % 20;
  if (k < 8) return 'epub';
  if (k < 15) return 'mobi';
  return 'txt';
}

FuzzCase buildCase(int seed) {
  final r = Rng(seed * 2654435761 + 12345);
  return switch (formatOf(seed)) {
    'epub' => epubCase(r),
    'mobi' => mobiCase(r),
    _ => txtCase(r),
  };
}

void main() {
  final config = FuzzConfig.fromEnvironment();
  late Directory root;

  setUpAll(() {
    root = Directory.systemTemp.createTempSync('text_fuzz_');
  });
  tearDownAll(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test(
    'the text parsers accept or refuse every mutated book',
    () async {
      final cwdBefore = _listing(Directory.current);
      final tally = KindTally();

      Future<void> runCase(int seed, FuzzRecorder rec) async {
        final c = buildCase(seed);
        rec.input = c.bytes;
        rec.kind = '${c.format} ${c.kinds.isEmpty ? '(none)' : c.kinds.first}';
        rec.notes = 'mutations: ${c.kinds}, promise: ${c.cert.name}';
        final dir = Directory('${root.path}/case')..createSync();
        try {
          await runAndCheck(c, dir, rec, tally);
          final leftovers = _listing(root);
          if (leftovers.length != 1 || leftovers.single != 'case') {
            throw FuzzFailure(
              'files appeared next to the case directory: $leftovers',
            );
          }
        } finally {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        }
      }

      final budget = config.budget;
      final result = await runFuzz(
        name: _name,
        config: config,
        runCase: runCase,
        caseLimit: const Duration(seconds: 30),
      );

      final lines = StringBuffer('per format (cases, accepted, refused):');
      for (final f in const ['epub', 'mobi', 'txt']) {
        final n = tally.byFormat[f] ?? 0;
        lines.write(
          '\n  ${f.padRight(5)} ${n.toString().padLeft(6)} cases '
          '(${(100 * n / max(1, result.cases)).toStringAsFixed(1)}%), '
          '${tally.acceptedByFormat[f] ?? 0} accepted, ${tally.refusedByFormat[f] ?? 0} refused',
        );
        final o = tally.oracle[f];
        if (o != null) {
          lines.write(
            '; rules: refuse-certain ${o[Cert.reject]}, accept-certain ${o[Cert.accept]}, open ${o[Cert.unknown]}',
          );
        }
      }
      lines.write('\nrefusals by reason:');
      final reasons = tally.refusals.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      for (final e in reasons) {
        lines.write('\n  ${e.value.toString().padLeft(6)}  ${e.key}');
      }
      lines.write('\nmutation kinds (accepted / refused):');
      final kinds = {...tally.accepted.keys, ...tally.refused.keys}.toList()
        ..sort();
      for (final k in kinds) {
        lines.write(
          '\n  ${(tally.accepted[k] ?? 0).toString().padLeft(6)} / '
          '${(tally.refused[k] ?? 0).toString().padRight(6)} $k',
        );
      }
      // ignore: avoid_print
      print(lines);

      expect(
        _listing(Directory.current),
        cwdBefore,
        reason: 'a case wrote into the working directory',
      );
      expect(
        result.failures.map((f) => 'seed ${f.seed}: ${f.message}'),
        isEmpty,
        reason: 'replay one case with FUZZ_SEED=<seed>',
      );
      expect(budget == null || result.cases > 0, isTrue);
      if (!config.replay) {
        // Each format got its fixed share of the cases (within one block of
        // 20 seeds).
        final share = {'epub': 8, 'mobi': 7, 'txt': 5};
        for (final e in share.entries) {
          final expected = result.cases * e.value / 20;
          expect(
            ((tally.byFormat[e.key] ?? 0) - expected).abs(),
            lessThanOrEqualTo(8),
            reason: 'format share of ${e.key}',
          );
        }
      }
    },
    timeout: Timeout(
      (config.budget ?? const Duration(hours: 2)) + const Duration(minutes: 10),
    ),
  );
}

List<String> _listing(Directory d) => [
  for (final e in d.listSync())
    if (e.path.split('/').last != 'build') e.path.split('/').last,
]..sort();
