/// FINDING (PLG-215, found by the shim fuzz test, seed 3364): a plugin that
/// adds properties to one object until the heap is full can kill the whole
/// process with a segmentation fault. This test PINS today's behaviour:
/// a child process fills a heap of 1,896,448 bytes that way and must die.
///
/// Cause (quickjs-ng v0.18.0, `resize_properties`, branch "only resize the
/// properties"): the shape is taken off the GC object list, then
/// `js_realloc(ctx, ...)` is called; when the shim's counting allocator
/// refuses (the heap is full), `js_realloc` throws the out-of-memory error
/// BEFORE it returns, creating that error object can run the GC, and the GC
/// follows the stale list pointers of the unlinked shape (JS_RunGC called
/// from JS_NewObjectFromShape, JS_MakeError2, JS_ThrowInternalError,
/// resize_properties). Which allocation is the refused one depends on the
/// heap limit and on what else is allocated, so a real plugin can aim at it.
///
/// The fix is a six-line change of the vendored engine (call `js_realloc_rt`
/// there, relink the shape, then throw), proven with a local patch that made
/// this repro and a sweep of 800 heap limits end in `E_MEMORY`. It was not
/// applied: the engine sources are also hashed into the SDK's WebAssembly
/// engine (`packages/plugin_sdk/engine/provenance.json`), which would need a
/// rebuild with the pinned Emscripten image (podman, network). When the engine
/// is fixed, this test fails: flip it to expect `RESULT 5 fault=5` (and see
/// `FUZZ_SHIM_KNOWN_CRASHES` in `test/fuzz/shim_generator.dart`).
@Timeout(Duration(seconds: 120))
library;

import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('FINDING PLG-215: filling the heap with the properties of one object '
      'kills the process (segmentation fault in the GC)', () async {
    final r = await Process.run(Platform.resolvedExecutable, [
      'run',
      'test/native/oom_shape_child.dart',
      '1896448',
    ]);
    final out = '${r.stdout}${r.stderr}';
    expect(
      out,
      isNot(contains('RESULT')),
      reason:
          'the engine no longer crashes here: the FINDING is fixed, flip '
          'this test to expect "RESULT 5 fault=5"\n$out',
    );
    expect(r.exitCode, isNot(0), reason: out);
    expect(
      out,
      anyOf(contains('CRASH'), contains('Segmentation')),
      reason: out,
    );
  });
}
