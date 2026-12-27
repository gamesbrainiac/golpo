/// Fuzz test of the sandbox shim: generated JavaScript through the vendored
/// QuickJS and its C shim (add-plugin-runtime task 2.15, PLG-215).
///
/// Excluded from the normal run and from `make check`: `tools/test.sh` passes
/// `-x fuzz`. Run it from the package folder with
/// `fvm dart test test/fuzz/shim_fuzz_test.dart --tags fuzz` (10,000 cases,
/// seeds 1 to 10000), or for a time budget with fresh seeds from the
/// repository root: `make fuzz [FUZZ_MINUTES=15]`. `FUZZ_SEED=<n>` replays one
/// case. The overview (kinds, what is certain for each, the invariants, how a
/// crash is reported) is the comment below the imports.
@Tags(['fuzz'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:cryptography/dart.dart';
import 'package:ffi/ffi.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';
import 'package:golpo_plugin_host/src/runtime/quickjs_sandbox.dart';
import 'package:test/test.dart';

import 'fuzz_support.dart';
import 'package_mutators.dart' show Rng;
import 'shim_generator.dart';

// ---------------------------------------------------------------- overview
//
// Run it with (from the package folder; the environment variables are those of
// `fuzz_support.dart`):
//
//     fvm dart test test/fuzz/shim_fuzz_test.dart --tags fuzz
//
// A failing case prints its seed; `FUZZ_SEED=<n>` replays exactly that case.
// The generated source is `rec.input`: a failing case saves it as
// `build/fuzz/shim-<seed>.bin`.
//
// A native crash kills this whole process, so before every case its seed is
// in `build/fuzz/shim-current-seed.txt` (the loop writes it), its source in
// `build/fuzz/shim-current-input.js` (or `.bin` after byte-level damage) and
// a line about its kind and limits in `build/fuzz/shim-current-case.txt`.
// A count line is printed every 500 cases. `make fuzz` (tools/fuzz/run.mjs)
// reads those files when a test dies without its `FUZZ-RESULT` line and
// says which seed it was running and how to replay it.
// `FUZZ_SHIM_ABORT_AT=<seed>` is the self-test of that: the process aborts
// (SIGABRT) just before that case runs.
//
// How a case is built (`shim_generator.dart`): from its seed alone,
//
// * most cases are programs from small grammars, and every program that is
//   not damaged is valid JavaScript, so a syntax error in one is a bug of
//   the generator and fails the case;
// * fewer are token-level damage (a token deleted, repeated, swapped,
//   replaced, inserted, the source cut, a bracket removed) and byte-level
//   damage (bit and byte flips, invalid UTF-8, NUL, truncation, splices) of
//   such programs; these may be refused by the parser, which is counted.
//
// What is CERTAIN for which kind (the generator states it with each plan;
// the checks below hold the shim to it):
//
// * `pure`: the call returns exactly the Dart twin of the JavaScript value
//   (strings with escapes and astral characters, odd keys, `__proto__` as
//   an own key, null-prototype and frozen objects, undefined-valued
//   properties dropped, other own properties of arrays ignored).
// * `boundary`: exactly 32 nested containers, 5000 array elements summed
//   over the value and 2 MiB of JSON are accepted; one more of each is
//   refused with `TOO_DEEP`, `TOO_MANY_ITEMS`, `TOO_LARGE`.
// * `refused`: cyclic values, proxies (also revoked), getters, setters,
//   functions, symbols, BigInt, NaN and the infinities, holes, undefined
//   elements, Date, RegExp, Map, Set, typed arrays, ArrayBuffer, DataView,
//   Promise, Error, boxed primitives, class instances, foreign prototypes
//   and lone surrogates (at any depth) are refused with their reason (and
//   detail where the header names one), no plugin code runs while they are
//   read (a counter bumped by every trap and getter stays 0) and the
//   runtime stays usable.
// * `hidden`: values that look hostile but are fine (non-enumerable
//   accessors, setters on the prototypes) are accepted and nothing runs.
// * `thrown`: the call raises exactly an exception (the right name and
//   message for native errors; `host.PluginError` with its record), the
//   runtime stays usable and no getter, proxy trap or accessor of the
//   thrown value ran.
// * `cpu`: loops, catastrophic regular expressions and endless job chains
//   end in exactly `CPU_BUDGET` (or `CANCELLED` when the test cancelled
//   from another thread), never later than the budget plus a margin;
//   some forms allocate first, so those are open.
// * `memory`: unbounded allocation ends in exactly `MEMORY`, also inside
//   try/catch/finally (uncatchable), under a CPU budget that cannot be the
//   cause.
// * `stack`: unbounded recursion (also through getters, proxies, toString,
//   JSON, sort and replace callbacks) ends in exactly `STACK`, inside
//   try/catch/finally too.
// * `promise` and `host`: promises settled in many orders and host calls
//   answered in a scripted order have exact results; refusals of host
//   arguments are rejections with `output-limit` or `invalid-output`; the
//   64th outstanding request is the last one queued.
// * `open`: a seeded mix of everything above, prototype pollution, eval,
//   `Function`, regular expressions, big strings and arrays near the heap
//   limit, loops near the CPU budget; nothing but the invariants is
//   certain.
// * `builtin`: one or two heavy engine built-ins (the cases of
//   `test/native/builtin_sweep_cases.dart` at random sizes), bare or inside
//   something that swallows exceptions, under a CPU budget of 1 to 60 ms, so
//   that the fault lands inside the polled loops of local engine patch 0003;
//   nothing but the invariants is certain.
//
// The invariants of EVERY case: each entry point returns a documented code
// (`INTERNAL`, `INVALID_HANDLE` and `STATE` never; `INVALID_ARGUMENT` only
// for refused host answers); a value that comes out is plain JSON within
// the 2 MiB, 32 deep and 5000 item limits with no lone surrogate (checked
// by a separate walk over the decoded value, not by the shim); error
// texts stay within their caps; a limit fault is sticky, equals
// `sandbox_fault`, and afterwards no code runs (`FAULTED`); a case that
// did not fault leaves a runtime that still evaluates; the CPU used never
// exceeds the budget by more than a margin when no fault was reported;
// the resident memory of the process does not grow past the heap limit
// plus a fixed margin in one case; freeing works once and a fresh sandbox
// works. A share of the cases (about 6%) goes through the real worker
// isolate (`PluginRuntime`) with a scripted host and cancel or dispose in
// the middle: it returns data-only or raises the documented error type
// with the right reason, keeps or discards the runtime as the lifecycle
// rules say, and a fresh runtime works afterwards.
//
// Counts: the run prints, besides the outcome table, how many cases were
// accepted, refused, threw, were limited, were refused by the parser
// (damaged programs only) and never settled. A run in which no valid
// program is accepted, or in which every damaged program dies in the
// parser, fails.

const _name = 'shim';

/// The default number of cases (about two minutes on a developer's Mac).
const _defaultCases = 10000;

/// Share of cases that go through the real worker isolate.
const _workerShare = 0.10;

void main() {
  final config = FuzzConfig.fromEnvironment(defaultCases: _defaultCases);
  late Directory dir;
  late _CancelHelper helper;
  late _Counts counts;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('shim_fuzz_');
    helper = await _CancelHelper.start();
    counts = _Counts();
    File('${dir.path}/canary.js').writeAsStringSync(_canarySource);
  });
  tearDownAll(() {
    helper.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test(
    'generated programs never crash the shim, hang, or break a limit',
    () async {
      final abortAt = int.tryParse(
        Platform.environment['FUZZ_SHIM_ABORT_AT'] ?? '',
      );
      final world = _World(dir, helper, counts, config.outDir);
      final startRss = ProcessInfo.currentRss;
      var midRss = 0;

      Future<void> runCase(int seed, FuzzRecorder rec) async {
        final r = Rng(seed);
        final sizeChoice = [2, 4, 8, 16][r.n(4)] << 20;
        final plan = generate(
          r,
          memoryBytes: sizeChoice,
          stackBytes: 256 << 10,
        );
        rec.input = plan.bytes;
        rec.kind = plan.kind.name;
        rec.notes = plan.label;
        _journal(config.outDir, seed, plan);
        if (abortAt == seed) {
          // A deliberate crash, to prove that a dead process is reported
          // with its seed.
          stderr.writeln('FUZZ_SHIM_ABORT_AT=$seed: aborting now');
          Process.killPid(pid, ProcessSignal.sigabrt);
          sleep(const Duration(seconds: 5));
        }
        if (seed % 500 == 0) {
          stdout.writeln(
            'FUZZ-PROGRESS name=$_name seed=$seed '
            'rss=${(ProcessInfo.currentRss / (1 << 20)).round()}MiB',
          );
        }
        final useWorker = r.chance(_workerShare);
        if (useWorker) {
          await world.runWorker(seed, r, plan, rec, sizeChoice);
        } else {
          await world.runDirect(seed, r, plan, rec, sizeChoice);
        }
        if (seed == config.baseSeed + 500) midRss = ProcessInfo.currentRss;
      }

      final budget = config.budget;
      final result = await runFuzz(
        name: _name,
        config: config,
        runCase: runCase,
        // The worker path starts isolates; one case still takes far less.
        warmupCases: 500,
      );
      _clearJournal(config.outDir);
      final c = counts;
      // ignore: avoid_print
      print(
        'direct ${c.direct}, worker ${c.worker}; '
        'accepted ${c.accepted}, refused ${c.refused}, threw ${c.threw}, '
        'limited ${c.limited}, parse errors ${c.parseErrors} '
        '(damaged programs ${c.damaged}, valid programs ${c.valid}), '
        'never settled ${c.unsettled}; certain outcomes checked '
        '${c.certain}, open ${c.open}; '
        'resident set ${(startRss / (1 << 20)).round()} MiB at start, '
        '${(midRss / (1 << 20)).round()} MiB after 500 cases, '
        '${(ProcessInfo.currentRss / (1 << 20)).round()} MiB at the end, '
        'max ${(result.maxRssBytes / (1 << 20)).round()} MiB',
      );
      expect(
        result.failures.map((f) => 'seed ${f.seed}: ${f.message}'),
        isEmpty,
        reason: 'replay one case with FUZZ_SEED=<seed>',
      );
      expect(budget == null || result.cases > 0, isTrue);
      if (!config.replay && result.cases >= 300) {
        // A fuzzer that is refused at the parser every time tests little.
        expect(
          c.accepted + c.refused + c.threw + c.limited,
          greaterThan(c.valid ~/ 2),
          reason: 'most valid programs must run to an outcome',
        );
        expect(c.accepted, greaterThan(result.cases ~/ 10));
        expect(c.limited, greaterThan(result.cases ~/ 20));
        if (c.damaged >= 100) {
          expect(
            c.parseErrors,
            greaterThan(c.damaged ~/ 10),
            reason: 'damage must reach the parser',
          );
          expect(
            c.damaged - c.parseErrors,
            greaterThan(c.damaged ~/ 20),
            reason: 'some damaged programs must still run',
          );
        }
      }
    },
    timeout: Timeout(
      (config.budget ?? const Duration(minutes: 40)) +
          const Duration(minutes: 10),
    ),
  );
}

// ---------------------------------------------------------------- journal

/// What a surviving file says about the case in progress, for a crash.
void _journal(Directory out, int seed, Plan plan) {
  out.createSync(recursive: true);
  final base = '${out.path}/$_name-current';
  for (final ext in ['js', 'bin']) {
    final f = File('$base-input.$ext');
    if (f.existsSync()) f.deleteSync();
  }
  File('$base-input.${plan.rawBytes == null ? 'js' : 'bin'}')
      .writeAsBytesSync(plan.bytes);
  File('$base-case.txt').writeAsStringSync(
    'seed: $seed\nkind: ${plan.kind.name}\nlabel: ${plan.label}\n'
    'host: ${plan.host.name}\nargs: ${plan.argsJson}\n'
    'replay: FUZZ_SEED=$seed fvm dart test test/fuzz/shim_fuzz_test.dart '
    '--tags fuzz\n',
  );
}

/// A run that ends normally leaves no case files behind (a dead one does).
void _clearJournal(Directory out) {
  for (final name in [
    '$_name-current-case.txt',
    '$_name-current-input.js',
    '$_name-current-input.bin',
  ]) {
    final f = File('${out.path}/$name');
    if (f.existsSync()) f.deleteSync();
  }
}

// ------------------------------------------------------------------ counts

class _Counts {
  int direct = 0, worker = 0;
  int accepted = 0, refused = 0, threw = 0, limited = 0;
  int parseErrors = 0, unsettled = 0;
  int damaged = 0, valid = 0;
  int certain = 0, open = 0;
}

// ------------------------------------------------------------ cancel helper

/// Stores into a cancel flag from another thread after a delay, like the
/// watchdog isolate does.
class _CancelHelper {
  _CancelHelper._(this._isolate, this._port);

  final Isolate _isolate;
  final SendPort _port;

  static Future<_CancelHelper> start() async {
    final ready = ReceivePort();
    final isolate = await Isolate.spawn(_helperMain, ready.sendPort);
    final port = await ready.first as SendPort;
    ready.close();
    return _CancelHelper._(isolate, port);
  }

  static void _helperMain(SendPort ready) {
    final inbox = ReceivePort();
    ready.send(inbox.sendPort);
    inbox.listen((msg) {
      final list = msg as List<Object?>;
      sleep(Duration(microseconds: list[1]! as int));
      golpo_qjs_flag_store(Pointer<Int32>.fromAddress(list[0]! as int), 1);
      (list[2]! as SendPort).send(true);
    });
  }

  /// Asks for a store after [micros]; completes (when awaited) once it was
  /// made. The flag must stay alive until then.
  Future<bool> cancelAfter(Pointer<Int32> flag, int micros) {
    final ack = ReceivePort();
    _port.send([flag.address, micros, ack.sendPort]);
    return ack.first.then((_) {
      ack.close();
      return true;
    });
  }

  void close() => _isolate.kill(priority: Isolate.immediate);
}

// ------------------------------------------------------------------- world

const _canarySource =
    'function search(q) { return {echo: q, items: [1, 2, 3]}; }\n'
    'function getDetails(id) { return {id: id}; }\n';

class _World {
  _World(this.dir, this.helper, this.counts, this.out);

  final Directory out;
  final Directory dir;
  final _CancelHelper helper;
  final _Counts counts;
  var _bundles = 0;

  // ------------------------------------------------------------ direct path

  Future<void> runDirect(
    int seed,
    Rng r,
    Plan plan,
    FuzzRecorder rec,
    int heap,
  ) async {
    counts.direct++;
    final c = _Check(seed, plan, rec);
    final mem = plan.roomy ? 32 << 20 : (plan.heapMiB ?? 0) << 20;
    final memory = mem > 0 ? mem : heap;
    final stack = (plan.stackKiB ?? r.pick<int>([64, 128, 256, 512])) << 10;
    final cpu = Duration(milliseconds: plan.cpuMs ?? 1500);
    final strict = !(plan.sloppyOk && r.chance(0.12));
    final life = _Life.pick(r, plan);
    final rssBefore = ProcessInfo.currentRss;
    final params =
        'direct: heap=${memory >> 10} KiB stack=${stack >> 10} KiB '
        'cpu=${cpu.inMilliseconds} ms strict=$strict life=${life.name}';
    File('${out.path}/$_name-current-case.txt')
        .writeAsStringSync('$params\n', mode: FileMode.append);
    if (Platform.environment.containsKey('FUZZ_SEED')) stdout.writeln(params);
    final flag = calloc<Int32>();
    Future<bool>? cancelAck;
    QuickJsSandbox? sb;
    try {
      try {
        sb = QuickJsSandbox.create(
          memoryLimit: memory,
          maxStackSize: stack,
          cancelFlag: flag,
          cpuBudget: cpu,
        );
      } on SandboxCreateException {
        c.fail('the sandbox could not be created ($memory, $stack)');
      }
      c.sb = sb;
      c.budget = cpu;
      _install(c, sb);

      // ---- evaluate
      sb.setBudget(cpu);
      final eval = sb.evalBytes(plan.bytes, strict: strict);
      c.general(eval, 'eval');
      SandboxResult? last;
      var cancelled = false;
      if (eval.code != GOLPO_QJS_OK) {
        c.afterEval(eval);
      } else {
        if (!plan.damaged) {
          for (final entry in ['search', 'getDetails']) {
            final (res, kind) = sb.inspectGlobal(entry);
            if (res.code != GOLPO_QJS_OK || kind != GlobalKind.function) {
              c.fail('$entry is not a function after a valid program ($kind)');
            }
          }
        }
        // ---- one or more calls
        if (life == _Life.cancelBefore) {
          golpo_qjs_flag_store(flag, 1);
          cancelled = true;
        } else if (life == _Life.cancelDuring) {
          cancelAck = helper.cancelAfter(flag, r.range(300, 15000));
          cancelled = true;
        }
        final calls = life == _Life.multi ? r.range(2, 4) : 1;
        for (var i = 0; i < calls; i++) {
          if (sb.fault != GOLPO_QJS_OK) {
            // Discarded: a call must say so and run nothing.
            final again = sb.call('search', plan.argsJson);
            if (again.code != GOLPO_QJS_E_FAULTED) {
              c.fail('call on a faulted sandbox returned ${again.code}');
            }
            break;
          }
          sb.setBudget(cpu);
          final same = i == 0 || r.chance(0.5);
          final entry = same ? 'search' : 'getDetails';
          final args = same ? plan.argsJson : _randomArgsJson(r);
          final call = sb.call(entry, args);
          c.general(call, 'call');
          final end = _pump(c, sb, call, plan, r, life);
          last = end;
          c.general(end, 'result');
          c.cpuCheck(sb);
          if (same) c.verify(end, cancelled: cancelled);
          if (end.code != GOLPO_QJS_OK &&
              end.code != GOLPO_QJS_E_EXCEPTION &&
              end.code != GOLPO_QJS_E_REJECTED) {
            break;
          }
        }
        if (life == _Life.abandon && sb.fault == GOLPO_QJS_OK) {
          final code = sb.abandon();
          if (code != GOLPO_QJS_OK) c.fail('abandon returned $code');
          final p = sb.poll();
          // (A budget spent by native work is only noticed at the next entry.)
          if (p.code != GOLPO_QJS_E_STATE && !_isFault(p.code)) {
            c.fail('poll after abandon returned ${p.code}, not STATE');
          }
          if (sb.hostOutstanding != 0) {
            c.fail('${sb.hostOutstanding} requests outstanding after abandon');
          }
        }
      }
      if (cancelAck != null) {
        // The other thread has stored its flag before anything below.
        await cancelAck;
        cancelAck = null;
      }
      _finish(c, sb, rssBefore, memory, last, cancelled: cancelled);
      if (life == _Life.freeEarly) {
        if (sb.free() != GOLPO_QJS_OK) c.fail('free did not return OK');
        if (sb.free() != GOLPO_QJS_OK) {
          c.fail('a second free did not return OK');
        }
      }
    } finally {
      if (sb != null && !sb.isFreed) sb.free();
      if (cancelAck != null) await cancelAck;
      calloc.free(flag);
    }
    _freshSandbox(c);
    c.record(counts);
  }

  void _install(_Check c, QuickJsSandbox sb) {
    for (final m in ['log.debug', 'log.info', 'log.warn', 'log.error']) {
      if (sb.defineHost(m, GOLPO_QJS_HOST_NOTIFY) != GOLPO_QJS_OK) {
        c.fail('defineHost($m) failed');
      }
    }
    for (final m in ['storage.get', 'storage.set', 'crypto.sha256']) {
      if (sb.defineHost(m, GOLPO_QJS_HOST_ASYNC) != GOLPO_QJS_OK) {
        c.fail('defineHost($m) failed');
      }
    }
    final inst = sb.installHost(apiVersion: '1.0');
    if (inst.code != GOLPO_QJS_OK) c.fail('installHost: ${inst.code}');
  }

  /// Settles the call: takes host requests, answers them as the plan's
  /// policy says, runs jobs, polls.
  SandboxResult _pump(
    _Check c,
    QuickJsSandbox sb,
    SandboxResult first,
    Plan plan,
    Rng r,
    _Life life,
  ) {
    var cur = first;
    final held = <HostRequestRecord>[];
    final watch = Stopwatch()..start();
    var rounds = 0;
    while (cur.code == GOLPO_QJS_PENDING) {
      if (++rounds > 20000 || watch.elapsedMilliseconds > 4000) {
        c.fail('the call did not end after $rounds rounds');
      }
      final taken = <HostRequestRecord>[];
      HostRequestRecord? req;
      while ((req = sb.nextHostRequest()) != null) {
        taken.add(req!);
      }
      var progressed = taken.isNotEmpty;
      final toAnswer = [...held, ...taken];
      held.clear();
      final order = plan.host == HostPolicy.reversed
          ? toAnswer.reversed.toList()
          : (r.chance(0.2) ? (toAnswer..shuffle(r.r)) : toAnswer);
      for (final q in order) {
        if (q.kind != GOLPO_QJS_HOST_ASYNC) continue;
        final end = _answer(c, sb, q, plan.host, r, held);
        if (end != null) return end;
      }
      if (sb.fault != GOLPO_QJS_OK) break;
      if (life == _Life.abandon && rounds == 1 && r.chance(0.5)) {
        c.interfered = true;
        return cur;
      }
      if (life == _Life.replace && rounds == 1) {
        // A second call replaces the kept promise.
        c.interfered = true;
        final again = sb.call('getDetails', '[]');
        c.general(again, 'replacing call');
        if (again.code != GOLPO_QJS_PENDING &&
            again.code != GOLPO_QJS_OK &&
            again.code != GOLPO_QJS_E_EXCEPTION &&
            again.code != GOLPO_QJS_E_REJECTED &&
            again.code < GOLPO_QJS_E_CANCELLED) {
          c.fail('replacing call returned ${again.code}');
        }
        return again;
      }
      final (jobs, executed) = sb.runJobs(
        r.pick([1, 7, 1000, pluginMaxJobsPerRun]),
      );
      c.general(jobs, 'jobs');
      if (_isFault(jobs.code) || jobs.code == GOLPO_QJS_E_FAULTED) {
        return jobs;
      }
      if (executed > 0) progressed = true;
      cur = sb.poll();
      c.general(cur, 'poll');
      if (cur.code == GOLPO_QJS_PENDING && !progressed && held.isEmpty) {
        break;
      }
    }
    if (cur.code == GOLPO_QJS_PENDING) c.unsettled = true;
    // Notify entries and requests queued by the last step.
    while (sb.fault == GOLPO_QJS_OK && sb.nextHostRequest() != null) {}
    sb.takeDroppedNotifications();
    return cur;
  }

  /// Answers one request; returns a result when the sandbox faulted while
  /// settling.
  SandboxResult? _answer(
    _Check c,
    QuickJsSandbox sb,
    HostRequestRecord q,
    HostPolicy policy,
    Rng r,
    List<HostRequestRecord> held,
  ) {
    final args = _decode(q.argsJson);
    String value() => jsonEncode([
      {'echo': args},
    ]);
    const errorJson =
        '[{"code":"network","message":"offline","reason":"offline"}]';
    SandboxResult settle(bool ok, String json) {
      final res = sb.settleHost(q.id, ok: ok, json: json);
      c.general(res, 'settle');
      return res;
    }

    SandboxResult? afterSettle(SandboxResult res) {
      if (_isFault(res.code) || res.code == GOLPO_QJS_E_FAULTED) return res;
      if (res.code == GOLPO_QJS_E_INVALID_ARGUMENT) {
        // The request is still waiting: say so with an error.
        final again = settle(false, errorJson);
        if (_isFault(again.code)) return again;
        if (again.code != GOLPO_QJS_OK && again.code != GOLPO_QJS_E_EXCEPTION) {
          c.fail('the request did not stay waiting after a refusal');
        }
      }
      return null;
    }

    switch (policy) {
      case HostPolicy.none:
      case HostPolicy.echo:
      case HostPolicy.reversed:
        return afterSettle(settle(true, value()));
      case HostPolicy.error:
        return afterSettle(settle(false, errorJson));
      case HostPolicy.never:
        return null;
      case HostPolicy.mixed:
        final pick = r.weighted([40, 14, 10, 10, 10, 8, 8]);
        switch (pick) {
          case 0:
            return afterSettle(settle(true, value()));
          case 1:
            return afterSettle(settle(false, r.pick(_errorAnswers)));
          case 2:
            return afterSettle(settle(true, jsonEncode([safe(r, 3).value])));
          case 3:
            return afterSettle(settle(r.chance(0.5), r.pick(_badAnswers)));
          case 4:
            held.add(q);
            return null;
          case 5:
            return null;
          default:
            return afterSettle(settle(true, r.pick(_hugeAnswers())));
        }
    }
  }

  static const _errorAnswers = [
    '[{"code":"network","message":"m","reason":"offline","retryAfterSeconds":3}]',
    '[{"code":"auth-required"}]',
    '[{}]',
    '[{"code":5,"message":{},"reason":[]}]',
    '[{"code":"rate-limited","retryAfterSeconds":1e308}]',
    '[{"code":"x","message":"\\u00e9\\ud83d\\ude00"}]',
    '[1]',
    '[null]',
    '[]',
    '[{"__proto__":{"code":"p"}}]',
  ];

  static const _badAnswers = [
    '[',
    '',
    '[1,2]',
    '[]',
    '{}',
    'null',
    '[NaN]',
    '[1e999]',
    '["\\ud800"]',
    '[{"a":1,"a":2}]',
    '[1] x',
    '\ufeff[1]',
    '[01]',
    "['x']",
    '[{"a":}]',
    '[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[1]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]',
  ];

  List<String> _hugeAnswers() => [
    jsonEncode([List<int>.filled(5001, 0)]),
    jsonEncode(['x' * (2 << 20)]),
    '${'[' * 40}1${']' * 40}',
    jsonEncode([
      {for (var i = 0; i < 3000; i++) 'k$i': i},
    ]),
  ];

  Object? _decode(String json) {
    try {
      return jsonDecode(json);
    } on FormatException {
      return json;
    }
  }

  String _randomArgsJson(Rng r) =>
      jsonEncode([for (var i = 0; i < r.n(3); i++) safe(r, 2).value]);

  /// Checks the sandbox after its last call: usability, sticky faults,
  /// memory growth, CPU used, the single free.
  void _finish(
    _Check c,
    QuickJsSandbox sb,
    int rssBefore,
    int memory,
    SandboxResult? last, {
    required bool cancelled,
  }) {
    c.afterwards(sb, last, cancelled: cancelled);
    final grown = ProcessInfo.currentRss - rssBefore;
    final allowed = memory * 4 + (128 << 20);
    if (grown > allowed) {
      c.fail(
        'resident memory grew by $grown bytes in one case, the heap limit '
        'is $memory (allowed $allowed)',
      );
    }
    sb.abandon();
    if (sb.fault == GOLPO_QJS_OK && sb.hostOutstanding != 0) {
      c.fail('${sb.hostOutstanding} host requests outstanding after abandon');
    }
  }

  /// A new sandbox works whatever the last one did.
  void _freshSandbox(_Check c) {
    final sb = QuickJsSandbox.create(
      memoryLimit: 2 << 20,
      maxStackSize: 128 << 10,
      cpuBudget: const Duration(seconds: 2),
    );
    try {
      final e = sb.eval(
        'function f(a) { return {a: [a, "x", null, true, {b: 2.5}]}; }',
      );
      if (e.code != GOLPO_QJS_OK) c.fail('a fresh sandbox cannot eval');
      final res = sb.call('f', '[7]');
      if (res.code != GOLPO_QJS_OK ||
          res.json != '{"a":[7,"x",null,true,{"b":2.5}]}') {
        c.fail('a fresh sandbox answered ${res.json} (${res.code})');
      }
    } finally {
      sb.free();
    }
  }

  // ------------------------------------------------------------ worker path

  Future<void> runWorker(
    int seed,
    Rng r,
    Plan plan,
    FuzzRecorder rec,
    int heap,
  ) async {
    counts.worker++;
    final c = _Check(seed, plan, rec)..worker = true;
    final file = File('${dir.path}/bundle-${_bundles++}.js')
      ..writeAsBytesSync(plan.bytes);
    final sha = hexOf(
      const DartSha256().hashSync(file.readAsBytesSync()).bytes,
    );
    final cpu = Duration(milliseconds: plan.cpuMs ?? 1500);
    final limits = SandboxLimits(
      memoryBytes: plan.roomy
          ? 32 << 20
          : (plan.heapMiB ?? 0) > 0
          ? plan.heapMiB! << 20
          : heap,
      stackBytes: (plan.stackKiB ?? r.pick<int>([128, 256, 512])) << 10,
      cpuBudget: cpu,
    );
    final dispatcher = _ScriptedHost(
      plan.host == HostPolicy.never ? HostPolicy.mixed : plan.host,
      Rng(seed ^ 0x5eed),
    );
    final runtime = PluginRuntime(
      PluginBundle(
        pluginId: 'fuzz.shim',
        capabilities: const {PluginCapability.search},
        bundlePath: file.path,
        sha256: sha,
      ),
      limits: limits,
      hostDispatcher: dispatcher,
      callDeadline: (_) => const Duration(seconds: 3),
      loadDeadline: const Duration(seconds: 3),
      cancelGrace: const Duration(seconds: 1),
      signInFlavour: SignInFlavour.open,
    );
    final life = _Life.pick(r, plan);
    File('${out.path}/$_name-current-case.txt').writeAsStringSync(
      'worker: heap=${limits.memoryBytes >> 10} KiB '
      'stack=${limits.stackBytes >> 10} KiB cpu=${cpu.inMilliseconds} ms '
      'life=${life.name}\n',
      mode: FileMode.append,
    );
    final calls = life == _Life.multi ? r.range(2, 3) : 1;
    var finished = false;
    var disposed = false;
    try {
      for (var i = 0; i < calls; i++) {
        final args = i == 0 ? plan.argsJson : _randomArgsJson(r);
        final decoded = jsonDecode(args) as List<Object?>;
        final interfere =
            i == 0 &&
            (life == _Life.cancelDuring || life == _Life.abandon) &&
            plan.kind != Kind.damagedByte;
        if (interfere) {
          final delay = r.range(0, 25);
          final dispose = life == _Life.abandon;
          unawaited(_interfere(runtime, delay, dispose, () => finished));
        }
        Object? value;
        PluginRuntimeException? error;
        try {
          value = await runtime.run('search', decoded);
        } on PluginRuntimeException catch (e) {
          error = e;
        }
        finished = true;
        c.workerOutcome(
          value,
          error,
          runtime,
          interfered: interfere,
          first: i == 0,
        );
        if (runtime.state == PluginRuntimeState.disposed) {
          disposed = true;
          break;
        }
        finished = false;
      }
      if (!disposed && life == _Life.freeEarly) {
        await runtime.unloadIfReady();
      }
    } finally {
      finished = true;
      await runtime.dispose().timeout(
        const Duration(seconds: 4),
        onTimeout: () => c.fail('dispose did not complete'),
      );
      if (runtime.state != PluginRuntimeState.disposed) {
        c.fail('the runtime is ${runtime.state.name} after dispose');
      }
      if (file.existsSync()) file.deleteSync();
    }
    await _canary(c, fresh: seed % 10 == 0);
    c.record(counts);
  }

  PluginRuntime? _canaryRuntime;

  Future<void> _canary(_Check c, {required bool fresh}) async {
    if (fresh) {
      await _canaryRuntime?.dispose();
      _canaryRuntime = null;
    }
    var rt = _canaryRuntime;
    if (rt == null || rt.state == PluginRuntimeState.disposed) {
      final file = File('${dir.path}/canary.js');
      rt = PluginRuntime(
        PluginBundle(
          pluginId: 'fuzz.canary',
          capabilities: const {PluginCapability.search},
          bundlePath: file.path,
          sha256: hexOf(
            const DartSha256().hashSync(file.readAsBytesSync()).bytes,
          ),
        ),
        limits: const SandboxLimits(
          memoryBytes: 4 << 20,
          stackBytes: 256 << 10,
          cpuBudget: Duration(seconds: 2),
        ),
        signInFlavour: SignInFlavour.open,
      );
      _canaryRuntime = rt;
    }
    try {
      final v = await rt.run('search', ['x']);
      if (!deepEquals(v, {
        'echo': 'x',
        'items': [1, 2, 3],
      })) {
        c.fail('the fresh runtime answered $v');
      }
    } on PluginRuntimeException catch (e) {
      c.fail('a fresh runtime failed: $e');
    }
  }

  Future<void> _interfere(
    PluginRuntime rt,
    int delayMs,
    bool dispose,
    bool Function() done,
  ) async {
    while (rt.state != PluginRuntimeState.busy) {
      if (done()) return;
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    await Future<void>.delayed(Duration(milliseconds: delayMs));
    if (done()) return;
    if (dispose) {
      await rt.dispose();
    } else {
      final id = rt.activeCallId;
      if (id != null) rt.cancel(id);
    }
  }
}

extension on PluginRuntime {
  /// Unloads an idle runtime (the idle-unload path), ignoring a refusal.
  Future<void> unloadIfReady() async {
    if (state == PluginRuntimeState.ready) await unload();
  }
}

/// The host of a worker case: answers as the plan's policy says.
final class _ScriptedHost implements HostDispatcher {
  _ScriptedHost(this.policy, this.r);

  final HostPolicy policy;
  final Rng r;
  final _held = <Completer<Object?>>[];
  final _args = <List<Object?>>[];
  Timer? _flush;

  @override
  Future<Object?> dispatch(HostRequest request) {
    switch (policy) {
      case HostPolicy.error:
        return Future.error(
          const HostCallError('network', 'offline', reason: 'offline'),
        );
      case HostPolicy.reversed:
        final c = Completer<Object?>();
        _held.add(c);
        _args.add(request.args);
        _flush ??= Timer(const Duration(milliseconds: 12), () {
          for (var i = _held.length - 1; i >= 0; i--) {
            if (!_held[i].isCompleted) _held[i].complete({'echo': _args[i]});
          }
          _held.clear();
          _args.clear();
          _flush = null;
        });
        return c.future;
      case HostPolicy.mixed:
        return switch (r.n(7)) {
          0 => Future.error(
            const HostCallError('network', 'offline', reason: 'offline'),
          ),
          1 => Future.error(
            const HostCallError('rate-limited', 'slow', retryAfterSeconds: 2),
          ),
          2 => Future.delayed(
            Duration(milliseconds: r.n(15)),
            () => {'echo': request.args},
          ),
          3 => Future.value(safe(r, 3).value),
          4 => Future.value('x' * (r.chance(0.5) ? 3 << 20 : 1000)),
          5 => Future.value(List<int>.filled(5001, 1)),
          _ => Future.value({'echo': request.args}),
        };
      case HostPolicy.none:
      case HostPolicy.echo:
      case HostPolicy.never:
        return Future.value({'echo': request.args});
    }
  }
}

// -------------------------------------------------------------- lifecycle

enum _Life {
  none,
  cancelBefore,
  cancelDuring,
  multi,
  abandon,
  replace,
  freeEarly;

  static _Life pick(Rng r, Plan plan) {
    final cancellable = plan.kind != Kind.pure && plan.kind != Kind.boundary;
    return _Life.values[r.weighted([
      56,
      cancellable ? 5 : 0,
      cancellable ? 11 : 3,
      20,
      6,
      3,
      4,
    ])];
  }
}

// ------------------------------------------------------------------ checks

bool _isFault(int code) =>
    code == GOLPO_QJS_E_CANCELLED ||
    code == GOLPO_QJS_E_CPU_BUDGET ||
    code == GOLPO_QJS_E_MEMORY ||
    code == GOLPO_QJS_E_STACK;

const _allowedCodes = {
  GOLPO_QJS_OK,
  GOLPO_QJS_PENDING,
  GOLPO_QJS_E_EXCEPTION,
  GOLPO_QJS_E_CANCELLED,
  GOLPO_QJS_E_CPU_BUDGET,
  GOLPO_QJS_E_MEMORY,
  GOLPO_QJS_E_STACK,
  GOLPO_QJS_E_FAULTED,
  GOLPO_QJS_E_REJECTED,
};

class _Check {
  _Check(this.seed, this.plan, this.rec);

  final int seed;
  final Plan plan;
  final FuzzRecorder rec;
  QuickJsSandbox? sb;
  Duration budget = Duration.zero;
  bool worker = false;
  bool unsettled = false;
  bool parseError = false;
  bool interfered = false;
  String category = 'threw';
  String outcome = 'unknown';
  SandboxResult? finalResult;

  Never fail(String message) => throw FuzzFailure(message);

  /// Invariants of any shim result.
  void general(SandboxResult res, String where) {
    final code = res.code;
    final ok =
        _allowedCodes.contains(code) ||
        code == GOLPO_QJS_E_NOT_FOUND ||
        code == GOLPO_QJS_E_INVALID_ARGUMENT ||
        (code == GOLPO_QJS_E_STATE && where == 'poll');
    if (!ok) fail('$where returned the undocumented status $code: $res');
    if (code == GOLPO_QJS_E_INVALID_ARGUMENT && where != 'settle') {
      fail('$where returned INVALID_ARGUMENT: $res');
    }
    // Texts stay within their caps (bytes).
    int bytes(String s) => utf8.encode(s).length;
    if (bytes(res.name) > 128 + 8) {
      fail('error name of ${bytes(res.name)} bytes');
    }
    if (bytes(res.message) > 4096 + 8) {
      fail('error message of ${bytes(res.message)} bytes');
    }
    if (bytes(res.stack) > 16384 + 8) {
      fail('error stack of ${bytes(res.stack)} bytes');
    }
    if (res.path != null) {
      final p = res.path!;
      if (p.length > 512 || !p.startsWith(r'$')) fail('bad error path "$p"');
      for (final u in p.codeUnits) {
        if (u < 0x20 || u > 0x7e) fail('error path is not printable ASCII');
      }
    }
    if (code == GOLPO_QJS_E_REJECTED) {
      if (res.reason < GOLPO_QJS_REASON_ACCESSOR ||
          res.reason > GOLPO_QJS_REASON_DUPLICATE_KEY) {
        fail('refused without a documented reason: $res');
      }
      if (res.json != null) fail('a refused value returned data');
    }
    if (code == GOLPO_QJS_E_EXCEPTION && res.json != null) {
      if (utf8.encode(res.json!).length > 1024) {
        fail('thrown detail over 1 KiB');
      }
      try {
        jsonDecode(res.json!);
      } on FormatException {
        fail('thrown detail is not JSON: ${res.json}');
      }
    }
    if (code == GOLPO_QJS_OK && res.json != null) _checkData(res.json!);
    final s = sb;
    if (s != null && !s.isFreed) {
      if (_isFault(code) && s.fault != code) {
        fail('result $code but the sandbox fault is ${s.fault}');
      }
      if (code == GOLPO_QJS_E_FAULTED && s.fault == GOLPO_QJS_OK) {
        fail('FAULTED on a healthy sandbox');
      }
      if (s.fault != GOLPO_QJS_OK && !_isFault(code)) {
        // A fault may only be reported later (an exception inside the same
        // entry point whose result was already built); every later entry
        // must then say FAULTED, which `afterwards` checks.
        if (code != GOLPO_QJS_E_EXCEPTION &&
            code != GOLPO_QJS_PENDING &&
            code != GOLPO_QJS_E_FAULTED &&
            code != GOLPO_QJS_E_NOT_FOUND &&
            code != GOLPO_QJS_E_INVALID_ARGUMENT &&
            code != GOLPO_QJS_E_STATE) {
          fail('the sandbox faulted (${s.fault}) but $where returned $code');
        }
      }
    }
  }

  /// A separate walk over the decoded value: plain JSON within the limits.
  void _checkData(String json) {
    if (utf8.encode(json).length > maxValueBytes) {
      fail(
        'a value of ${utf8.encode(json).length} bytes came out (limit 2 MiB)',
      );
    }
    final Object? value;
    try {
      value = jsonDecode(json);
    } on FormatException catch (e) {
      fail('the shim produced invalid JSON: ${e.message}');
    }
    var items = 0;
    void walk(Object? v, int depth) {
      switch (v) {
        case null || bool():
          return;
        case num():
          if (!v.isFinite) fail('non-finite number came out');
        case String():
          _checkString(v);
        case List<Object?>():
          if (depth > maxValueDepth) {
            fail('a value $depth levels deep came out (limit 32)');
          }
          items += v.length;
          if (items > maxValueItems) {
            fail('$items array elements came out (limit 5000)');
          }
          for (final e in v) {
            walk(e, depth + 1);
          }
        case Map<String, Object?>():
          if (depth > maxValueDepth) {
            fail('a value $depth levels deep came out (limit 32)');
          }
          for (final e in v.entries) {
            _checkString(e.key);
            walk(e.value, depth + 1);
          }
        default:
          fail('${v.runtimeType} came out');
      }
    }

    walk(value, 1);
  }

  void _checkString(String s) {
    final u = s.codeUnits;
    for (var i = 0; i < u.length; i++) {
      final c = u[i];
      if (c >= 0xd800 && c <= 0xdbff) {
        if (i + 1 >= u.length || u[i + 1] < 0xdc00 || u[i + 1] > 0xdfff) {
          fail('a lone high surrogate came out');
        }
        i++;
      } else if (c >= 0xdc00 && c <= 0xdfff) {
        fail('a lone low surrogate came out');
      }
    }
  }

  /// The eval did not succeed: allowed for damaged programs (a syntax
  /// error), a limit fault, or an exception at top level.
  void afterEval(SandboxResult res) {
    finalResult = res;
    if (!plan.damaged) {
      fail('a valid program failed to evaluate: $res');
    }
    if (res.code == GOLPO_QJS_E_EXCEPTION) {
      parseError = true;
      outcome = 'parse-or-load-error ${res.name.isEmpty ? '-' : res.name}';
    } else if (res.code == GOLPO_QJS_E_REJECTED) {
      // The completion value of a damaged script may be a refused value.
      outcome = 'refused ${_reasonName(res.reason)} at load';
      category = 'refused';
    } else if (_isFault(res.code)) {
      outcome = 'limited ${_faultName(res.code)} at load';
    } else {
      fail('eval of a damaged program returned ${res.code}');
    }
  }

  /// Compares the last result with the plan's certain outcome.
  void verify(SandboxResult res, {required bool cancelled}) {
    finalResult = res;
    if (interfered) return;
    final s = sb!;
    final e = plan.expect;
    if (res.code == GOLPO_QJS_PENDING) {
      if (e is! ExpectOpen && !plan.damaged) {
        fail('the call never settled, expected ${e.runtimeType}');
      }
      return;
    }
    // A cancel from the test may end any run early.
    if (cancelled && res.code == GOLPO_QJS_E_CANCELLED) return;
    if (plan.damaged) return;
    switch (e) {
      case ExpectOpen():
        return;
      case ExpectValue(:final value):
        if (res.code != GOLPO_QJS_OK) {
          fail('expected a value, got $res');
        }
        final got = res.json == null ? null : jsonDecode(res.json!);
        if (!deepEquals(got, value)) {
          fail('wrong value: got ${res.json}, expected ${jsonEncode(value)}');
        }
      case ExpectReject(:final reason, :final detail):
        if (res.code != GOLPO_QJS_E_REJECTED) {
          fail('expected a refusal, got $res');
        }
        if (reason != null && res.reason != reason) {
          fail('refused as reason ${res.reason}, expected $reason ($res)');
        }
        if (detail != null && res.detail != detail) {
          fail('refused with detail ${res.detail}, expected $detail ($res)');
        }
        if (res.path == null) fail('a refusal without a path');
        _noPluginCodeRan(s);
      case ExpectThrow(:final name, :final message, :final pluginError):
        if (res.code != GOLPO_QJS_E_EXCEPTION) {
          fail('expected an exception, got $res');
        }
        if (name != null && res.name != name) {
          fail('thrown name "${res.name}", expected "$name"');
        }
        if (message != null && res.message != message) {
          fail('thrown message "${res.message}", expected "$message"');
        }
        if (pluginError) {
          final j = res.json == null ? null : jsonDecode(res.json!);
          if (j is! Map || j['origin'] != 'plugin') {
            fail('a thrown PluginError without its record: ${res.json}');
          }
        }
        _noPluginCodeRan(s);
      case ExpectFault(:final code):
        if (res.code != code) {
          fail('expected the ${_faultName(code)} fault, got $res');
        }
        if (s.fault != code) {
          fail('sandbox_fault is ${s.fault}, expected $code');
        }
    }
  }

  /// No getter, trap or toJSON of the plan ran while its value was read.
  void _noPluginCodeRan(QuickJsSandbox s) {
    if (s.fault != GOLPO_QJS_OK) return;
    s.setBudget(const Duration(seconds: 1));
    final hits = s.eval('__hits');
    if (hits.code == GOLPO_QJS_OK && hits.json != '0') {
      fail('plugin code ran while a value was read (__hits = ${hits.json})');
    }
  }

  /// The CPU limit holds: without a fault, no more than the budget plus a
  /// margin was used (measured right after the call, before any check
  /// restarts the budget).
  void cpuCheck(QuickJsSandbox s) {
    if (s.fault != GOLPO_QJS_OK) return;
    final used = s.cpuUsed;
    if (used > budget + const Duration(milliseconds: 400)) {
      fail(
        'ran ${used.inMilliseconds} ms of CPU without a fault, the budget '
        'is ${budget.inMilliseconds} ms',
      );
    }
  }

  /// After the last call: sticky faults and usability.
  void afterwards(
    QuickJsSandbox s,
    SandboxResult? last, {
    required bool cancelled,
  }) {
    if (s.fault != GOLPO_QJS_OK) {
      final fault = s.fault;
      // Discarded: nothing runs any more.
      for (final res in [
        s.eval('1 + 1'),
        s.call('search', '[]'),
        s.runJobs().$1,
      ]) {
        if (res.code != GOLPO_QJS_E_FAULTED) {
          fail('after fault $fault an entry point returned ${res.code}');
        }
      }
      if (s.fault != fault) fail('the fault changed from $fault to ${s.fault}');
    } else {
      s.setBudget(const Duration(seconds: 2));
      final r = s.eval('1 + 1');
      final cancelledNow =
          cancelled &&
          r.code == GOLPO_QJS_E_CANCELLED &&
          s.fault == GOLPO_QJS_E_CANCELLED;
      if (!cancelledNow && (r.code != GOLPO_QJS_OK || r.json != '2')) {
        fail('the runtime is unusable after a case without a fault: $r');
      }
    }
  }

  // ---- worker outcomes

  void workerOutcome(
    Object? value,
    PluginRuntimeException? error,
    PluginRuntime runtime, {
    required bool interfered,
    required bool first,
  }) {
    final e = plan.expect;
    final certain = first && !plan.damaged && e is! ExpectOpen && !interfered;
    if (error == null) {
      _checkPlainData(value);
      outcome = 'accepted value';
      category = 'accepted';
      if (certain) {
        if (e is! ExpectValue) {
          fail('a value came back, expected ${e.runtimeType}');
        }
        if (!deepEquals(value, e.value)) {
          fail(
            'wrong value ${jsonEncode(value)}, expected ${jsonEncode(e.value)}',
          );
        }
      }
      if (runtime.state != PluginRuntimeState.ready &&
          runtime.state != PluginRuntimeState.disposed) {
        fail('state ${runtime.state.name} after a value');
      }
      return;
    }
    switch (error) {
      case final PluginFault f:
        outcome = 'fault ${f.reason.wireName}';
        category = switch (f.reason) {
          PluginFaultReason.cpuLimit ||
          PluginFaultReason.memoryLimit => 'limited',
          PluginFaultReason.outputLimit ||
          PluginFaultReason.invalidOutput => 'refused',
          _ => 'threw',
        };
        const discards = {
          PluginFaultReason.cpuLimit,
          PluginFaultReason.memoryLimit,
        };
        if (discards.contains(f.reason) &&
            runtime.state != PluginRuntimeState.unloaded &&
            runtime.state != PluginRuntimeState.disposed) {
          fail('state ${runtime.state.name} after ${f.reason.wireName}');
        }
        if (certain) _workerExpectFault(e, f);
      case PluginReportedError():
        outcome = 'reported ${error.code}';
        category = 'threw';
        if (certain && (e is! ExpectThrow || !e.pluginError)) {
          fail('a reported error came back, expected ${e.runtimeType}');
        }
      case PluginCallCancelled() || PluginRuntimeDisposed():
        outcome = 'cancelled';
        category = 'limited';
        if (!interfered) {
          fail('a call ended as cancelled with no cancel: $error');
        }
      default:
        fail('an unexpected error type: $error');
    }
  }

  void _workerExpectFault(Expect e, PluginFault f) {
    switch (e) {
      case ExpectFault(:final code):
        final want = switch (code) {
          GOLPO_QJS_E_CPU_BUDGET => PluginFaultReason.cpuLimit,
          _ => PluginFaultReason.memoryLimit,
        };
        if (f.reason != want) {
          fail('fault ${f.reason.wireName}, expected ${want.wireName}');
        }
      case ExpectReject(:final reason):
        final want = switch (reason) {
          GOLPO_QJS_REASON_TOO_DEEP ||
          GOLPO_QJS_REASON_TOO_MANY_ITEMS ||
          GOLPO_QJS_REASON_TOO_LARGE => PluginFaultReason.outputLimit,
          _ => PluginFaultReason.invalidOutput,
        };
        if (reason != null && f.reason != want) {
          fail('fault ${f.reason.wireName}, expected ${want.wireName}');
        }
        if (reason == null &&
            f.reason != PluginFaultReason.outputLimit &&
            f.reason != PluginFaultReason.invalidOutput) {
          fail('fault ${f.reason.wireName}, expected a refused value');
        }
      case ExpectThrow(:final name, :final message, :final pluginError):
        if (pluginError) fail('a PluginError became a ${f.reason.wireName}');
        if (f.reason != PluginFaultReason.exception) {
          fail('fault ${f.reason.wireName}, expected an exception');
        }
        final t = f.thrown;
        if (name != null && t != null && t.name != name) {
          fail('thrown name "${t.name}", expected "$name"');
        }
        if (message != null && t != null && t.message != message) {
          fail('thrown message "${t.message}", expected "$message"');
        }
      case ExpectValue():
        fail(
          'a fault ${f.reason.wireName} where a value was certain: ${f.message}',
        );
      case ExpectOpen():
        return;
    }
  }

  void _checkPlainData(Object? v) {
    final text = jsonEncode(v);
    _checkData(text);
  }

  // ---- bookkeeping

  void record(_Counts counts) {
    final res = finalResult;
    if (!worker) {
      if (res == null) {
        outcome = 'unknown';
      } else if (res.code == GOLPO_QJS_OK) {
        outcome = res.json == null ? 'accepted undefined' : 'accepted value';
        category = 'accepted';
      } else if (res.code == GOLPO_QJS_E_REJECTED) {
        outcome = 'refused ${_reasonName(res.reason)}';
        category = 'refused';
      } else if (res.code == GOLPO_QJS_E_EXCEPTION) {
        category = parseError ? 'parse' : 'threw';
        if (!parseError) outcome = 'threw';
      } else if (_isFault(res.code)) {
        outcome = parseError ? outcome : 'limited ${_faultName(res.code)}';
        category = 'limited';
      } else if (res.code == GOLPO_QJS_PENDING) {
        outcome = 'never settled';
        category = 'unsettled';
      } else if (res.code == GOLPO_QJS_E_NOT_FOUND) {
        outcome = 'entry point missing';
        category = 'threw';
      } else {
        outcome = 'other ${res.code}';
      }
    }
    rec.outcome = '${worker ? 'worker' : 'direct'} $outcome';
    if (plan.damaged) {
      counts.damaged++;
    } else {
      counts.valid++;
    }
    switch (category) {
      case 'accepted':
        counts.accepted++;
      case 'refused':
        counts.refused++;
      case 'limited':
        counts.limited++;
      case 'parse':
        counts.parseErrors++;
      case 'unsettled':
        counts.unsettled++;
      default:
        counts.threw++;
    }
    if (plan.expect is ExpectOpen) {
      counts.open++;
    } else {
      counts.certain++;
    }
  }
}

String _faultName(int code) => switch (code) {
  GOLPO_QJS_E_CANCELLED => 'cancelled',
  GOLPO_QJS_E_CPU_BUDGET => 'cpu',
  GOLPO_QJS_E_MEMORY => 'memory',
  GOLPO_QJS_E_STACK => 'stack',
  _ => 'fault$code',
};

String _reasonName(int reason) =>
    const {
      GOLPO_QJS_REASON_ACCESSOR: 'accessor',
      GOLPO_QJS_REASON_PROXY: 'proxy',
      GOLPO_QJS_REASON_UNSUPPORTED_TYPE: 'unsupported-type',
      GOLPO_QJS_REASON_CYCLE: 'cycle',
      GOLPO_QJS_REASON_TOO_DEEP: 'too-deep',
      GOLPO_QJS_REASON_TOO_MANY_ITEMS: 'too-many-items',
      GOLPO_QJS_REASON_TOO_LARGE: 'too-large',
      GOLPO_QJS_REASON_INVALID_STRING: 'invalid-string',
    }[reason] ??
    'reason$reason';

/// Number-aware deep equality (1 equals 1.0, key order is free).
bool deepEquals(Object? a, Object? b) {
  if (a is num && b is num) return a == b;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (!b.containsKey(k) || !deepEquals(a[k], b[k])) return false;
    }
    return true;
  }
  return a == b;
}
