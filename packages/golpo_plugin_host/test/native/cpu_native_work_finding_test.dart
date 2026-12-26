/// FINDING (PLG-215, found by the shim fuzz test, seed 1370387611 of one
/// run): the CPU budget (and the cancel flag) are only looked at by the
/// engine's interrupt handler, which the interpreter polls every few
/// thousand operations. A loop whose every iteration is one heavy native
/// call (`host.log.info(cycle, 2 MiB string)`: the shim serialises the
/// arguments, about 5 ms each) therefore runs 300 iterations, 1.5 s of CPU,
/// under a 30 ms budget, without a fault. A plugin can stretch that to
/// thousands of iterations (until the worker's wall-clock deadline).
/// This test PINS today's behaviour. When the shim polls the interrupt inside
/// its native work, it fails: flip it to expect `GOLPO_QJS_E_CPU_BUDGET`.
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';
import 'package:golpo_plugin_host/src/runtime/quickjs_sandbox.dart';
import 'package:test/test.dart';

void main() {
  test('FINDING PLG-215: a loop of heavy native calls runs far past the CPU '
      'budget without a fault', () {
    final sb = QuickJsSandbox.create(
      memoryLimit: 8 << 20,
      maxStackSize: 256 << 10,
      cpuBudget: const Duration(milliseconds: 30),
    );
    addTearDown(sb.free);
    sb.defineHost('log.info', GOLPO_QJS_HOST_NOTIFY);
    expect(sb.installHost(apiVersion: '1.0').code, GOLPO_QJS_OK);
    sb.setBudget(const Duration(milliseconds: 30));
    expect(
      sb
          .eval(
            'function f() { for (var i = 0; i < 300; i++) '
            "host.log.info({}, 'x'.repeat(2097150)); }",
          )
          .code,
      GOLPO_QJS_OK,
    );
    sb.setBudget(const Duration(milliseconds: 30));
    final r = sb.call('f');
    expect(r.code, GOLPO_QJS_OK, reason: '$r');
    expect(sb.fault, GOLPO_QJS_OK);
    expect(
      sb.cpuUsed,
      greaterThan(const Duration(milliseconds: 300)),
      reason: 'ran ${sb.cpuUsed} under a 30 ms budget',
    );
  });
}
