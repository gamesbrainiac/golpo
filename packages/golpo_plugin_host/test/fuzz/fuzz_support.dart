/// The shared loop of every fuzz test of the repository (add-plugin-runtime
/// task 1.10; `make fuzz`, docs/ci.md "Adding a fuzz test").
///
/// A fuzz test builds one case from one integer seed and checks it; this file
/// runs many seeds, times and bounds them, prints a result line the
/// `make fuzz` runner reads, saves the input of a failing case and lets
/// `FUZZ_SEED=<n>` replay exactly one.
///
/// Environment (all optional):
///
/// * `FUZZ_SEED=<n>`: run exactly the case with seed n and nothing else.
/// * `FUZZ_SEED_BASE=<n>`: the first seed (default 1); case i uses n + i.
/// * `FUZZ_CASES=<n>`: how many cases (default 10000, or unlimited when a
///   time budget is set).
/// * `FUZZ_BUDGET_SECONDS=<n>`: stop starting new cases after n seconds.
/// * `FUZZ_OUT=<dir>`: where a failing input is saved (default `build/fuzz`
///   under the working directory, which git ignores).
library;

import 'dart:io';
import 'dart:typed_data';

/// What a fuzz test run was asked to do.
class FuzzConfig {
  const FuzzConfig({
    required this.baseSeed,
    required this.cases,
    required this.budget,
    required this.replay,
    required this.outDir,
  });

  factory FuzzConfig.fromEnvironment({
    int defaultCases = 10000,
    Map<String, String>? environment,
  }) {
    final env = environment ?? Platform.environment;
    int? number(String name) => int.tryParse(env[name] ?? '');
    final replay = number('FUZZ_SEED');
    final budgetSeconds = number('FUZZ_BUDGET_SECONDS');
    final cases = number('FUZZ_CASES');
    return FuzzConfig(
      baseSeed: replay ?? number('FUZZ_SEED_BASE') ?? 1,
      cases: replay != null
          ? 1
          : cases ?? (budgetSeconds != null ? null : defaultCases),
      budget: budgetSeconds == null || replay != null
          ? null
          : Duration(seconds: budgetSeconds),
      replay: replay != null,
      outDir: Directory(env['FUZZ_OUT'] ?? 'build/fuzz'),
    );
  }

  final int baseSeed;

  /// Null means "until the budget is spent".
  final int? cases;
  final Duration? budget;
  final bool replay;
  final Directory outDir;
}

/// What one case tells the loop. Set [input] as early as possible so a crash
/// still saves the bytes; set [outcome] to a short stable label ("accepted",
/// "rejected package.unsafe-path", ...) for the accepted-versus-refused table.
class FuzzRecorder {
  Uint8List? input;
  String kind = '';
  String outcome = '';
  String? notes;
}

/// A check of a fuzz test failed (an escaped exception is also a failure).
class FuzzFailure implements Exception {
  FuzzFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class FuzzFailureRecord {
  FuzzFailureRecord(this.seed, this.message, this.savedAs);
  final int seed;
  final String message;
  final String? savedAs;
}

class FuzzResult {
  FuzzResult({
    required this.name,
    required this.cases,
    required this.firstSeed,
    required this.lastSeed,
    required this.duration,
    required this.failures,
    required this.outcomes,
    required this.kinds,
    required this.maxRssBytes,
    required this.slowest,
  });

  final String name;
  final int cases;
  final int firstSeed;
  final int lastSeed;
  final Duration duration;
  final List<FuzzFailureRecord> failures;
  final Map<String, int> outcomes;
  final Map<String, int> kinds;
  final int maxRssBytes;
  final Duration slowest;

  String get resultLine =>
      'FUZZ-RESULT name=$name cases=$cases '
      'seeds=$firstSeed..$lastSeed duration=${duration.inMilliseconds / 1000}s '
      'failures=${failures.length} status=${failures.isEmpty ? 'PASS' : 'FAIL'}';
}

/// Runs the loop. [runCase] must throw (anything) on a failed check.
///
/// Limits per case: [caseLimit] of wall time, and the resident set may not
/// grow by more than [rssGrowthLimit] bytes over its value after
/// [warmupCases] cases (checked every [rssEvery] cases). A hang inside one
/// case cannot be interrupted from inside the isolate; the seed of the case
/// in progress is therefore written to `<out>/<name>-current-seed.txt` before
/// each case, and the surrounding test timeout (or `make fuzz`) ends the run.
Future<FuzzResult> runFuzz({
  required String name,
  required FuzzConfig config,
  required Future<void> Function(int seed, FuzzRecorder rec) runCase,
  Duration caseLimit = const Duration(seconds: 5),
  int rssGrowthLimit = 1536 * 1024 * 1024,
  int warmupCases = 500,
  int rssEvery = 25,
  int maxFailures = 10,
  void Function(String line)? log,
}) async {
  final out = log ?? print;
  final stopwatch = Stopwatch()..start();
  final failures = <FuzzFailureRecord>[];
  final outcomes = <String, int>{};
  final kinds = <String, int>{};
  final seedFile = File('${config.outDir.path}/$name-current-seed.txt');
  config.outDir.createSync(recursive: true);
  var rssBaseline = 0;
  var maxRss = 0;
  var slowest = Duration.zero;
  var done = 0;
  var lastSeed = config.baseSeed - 1;

  while (true) {
    final limit = config.cases;
    if (limit != null && done >= limit) break;
    final budget = config.budget;
    if (budget != null && stopwatch.elapsed >= budget) break;
    final seed = config.baseSeed + done;
    lastSeed = seed;
    seedFile.writeAsStringSync('$seed');
    final rec = FuzzRecorder();
    final caseWatch = Stopwatch()..start();
    String? failure;
    try {
      await runCase(seed, rec);
    } on FuzzFailure catch (e) {
      failure = e.message;
    } catch (e, s) {
      failure =
          'an unexpected ${e.runtimeType} escaped: $e\n'
          '${s.toString().split('\n').take(12).join('\n')}';
    }
    caseWatch.stop();
    if (caseWatch.elapsed > slowest) slowest = caseWatch.elapsed;
    if (failure == null && caseWatch.elapsed > caseLimit) {
      failure =
          'the case took ${caseWatch.elapsed.inMilliseconds} ms, '
          'the limit is ${caseLimit.inMilliseconds} ms';
    }
    done++;
    if (done % rssEvery == 0 || done == warmupCases) {
      final rss = ProcessInfo.currentRss;
      if (rss > maxRss) maxRss = rss;
      if (done == warmupCases) rssBaseline = rss;
      if (done > warmupCases && rss - rssBaseline > rssGrowthLimit) {
        failure ??=
            'memory grew from $rssBaseline to $rss bytes '
            '(limit +$rssGrowthLimit)';
      }
    }
    kinds.update(
      rec.kind.isEmpty ? 'unknown' : rec.kind,
      (n) => n + 1,
      ifAbsent: () => 1,
    );
    outcomes.update(
      rec.outcome.isEmpty ? 'unknown' : rec.outcome,
      (n) => n + 1,
      ifAbsent: () => 1,
    );
    if (failure != null) {
      final saved = _save(config.outDir, name, seed, rec, failure);
      failures.add(FuzzFailureRecord(seed, failure, saved));
      out(
        'FUZZ-FAILURE name=$name seed=$seed (replay: FUZZ_SEED=$seed) '
        '${rec.kind}: $failure'
        '${saved == null ? '' : '\n  input saved to $saved'}',
      );
      if (failures.length >= maxFailures) break;
    }
  }
  final rss = ProcessInfo.currentRss;
  if (rss > maxRss) maxRss = rss;
  try {
    seedFile.deleteSync();
  } on FileSystemException {
    // Nothing to clean.
  }
  final result = FuzzResult(
    name: name,
    cases: done,
    firstSeed: config.baseSeed,
    lastSeed: lastSeed,
    duration: stopwatch.elapsed,
    failures: failures,
    outcomes: outcomes,
    kinds: kinds,
    maxRssBytes: maxRss,
    slowest: slowest,
  );
  out(_table('outcomes', outcomes, done));
  out(_table('mutation kinds', kinds, done));
  out(
    'max resident set ${(maxRss / (1024 * 1024)).round()} MiB, '
    'slowest case ${slowest.inMilliseconds} ms',
  );
  out(result.resultLine);
  return result;
}

String _table(String title, Map<String, int> counts, int total) {
  final rows = counts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final b = StringBuffer('$title ($total cases):');
  for (final e in rows) {
    final pct = (100 * e.value / (total == 0 ? 1 : total)).toStringAsFixed(1);
    b.write(
      '\n  ${e.value.toString().padLeft(7)}  ${pct.padLeft(5)}%  ${e.key}',
    );
  }
  return b.toString();
}

String? _save(
  Directory dir,
  String name,
  int seed,
  FuzzRecorder rec,
  String failure,
) {
  try {
    dir.createSync(recursive: true);
    final base = '${dir.path}/$name-$seed';
    final input = rec.input;
    if (input != null) File('$base.bin').writeAsBytesSync(input);
    File('$base.txt').writeAsStringSync(
      'seed: $seed\nkind: ${rec.kind}\noutcome: ${rec.outcome}\n'
      '${rec.notes == null ? '' : 'notes: ${rec.notes}\n'}'
      'failure: $failure\nreplay: FUZZ_SEED=$seed\n',
    );
    return input != null ? '$base.bin' : '$base.txt';
  } on FileSystemException {
    return null;
  }
}
