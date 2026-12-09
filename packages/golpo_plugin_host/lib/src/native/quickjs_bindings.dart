// SEED bindings for task PLG-202: just enough to prove the native build works
// (smoke test). Task 2.3 replaces or extends this file with the full binding
// set (ffigen or hand-written) and the runtime wrapper. Not exported from the
// package barrel; no sandbox policy lives here.
//
// The asset id of these `@Native` externals is this file's library URI,
// `package:golpo_plugin_host/src/native/quickjs_bindings.dart`, which is the
// assetName hook/build.dart registers (do not move or rename this file
// without changing the hook).
import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// Opaque `JSRuntime*`.
final class JSRuntime extends Opaque {}

/// Opaque `JSContext*`.
final class JSContext extends Opaque {}

@Native<Pointer<JSRuntime> Function()>(symbol: 'JS_NewRuntime')
external Pointer<JSRuntime> jsNewRuntime();

@Native<Void Function(Pointer<JSRuntime>)>(symbol: 'JS_FreeRuntime')
external void jsFreeRuntime(Pointer<JSRuntime> rt);

@Native<Pointer<JSContext> Function(Pointer<JSRuntime>)>(
  symbol: 'JS_NewContext',
)
external Pointer<JSContext> jsNewContext(Pointer<JSRuntime> rt);

@Native<Void Function(Pointer<JSContext>)>(symbol: 'JS_FreeContext')
external void jsFreeContext(Pointer<JSContext> ctx);

@Native<
  Pointer<Utf8> Function(Pointer<JSContext>, Pointer<Utf8>, Size, Pointer<Int>)
>(symbol: 'golpo_qjs_eval_to_string')
external Pointer<Utf8> golpoQjsEvalToString(
  Pointer<JSContext> ctx,
  Pointer<Utf8> source,
  int length,
  Pointer<Int> isError,
);

@Native<Void Function(Pointer<Utf8>)>(symbol: 'golpo_qjs_free_string')
external void golpoQjsFreeString(Pointer<Utf8> s);

/// Result of [evalToString]: the string form of the value, or of the thrown
/// exception when [isError] is true.
typedef EvalResult = ({String text, bool isError});

/// Evaluates [source] as a global script in [ctx] (smoke-test helper).
EvalResult evalToString(Pointer<JSContext> ctx, String source) {
  final bytes = source.toNativeUtf8();
  final flag = calloc<Int>();
  try {
    final out = golpoQjsEvalToString(ctx, bytes, bytes.length, flag);
    final text = out == nullptr ? '' : out.toDartString();
    if (out != nullptr) golpoQjsFreeString(out);
    return (text: text, isError: flag.value != 0);
  } finally {
    calloc.free(flag);
    calloc.free(bytes);
  }
}
