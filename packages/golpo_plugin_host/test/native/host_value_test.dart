// Shim API version 7: read-only string members inside a namespace
// (`host.auth.callbackUrl`, task 4.8).
import 'dart:convert';

import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';
import 'package:golpo_plugin_host/src/runtime/quickjs_sandbox.dart';
import 'package:test/test.dart';

QuickJsSandbox _sandbox() {
  final sb = QuickJsSandbox.create(memoryLimit: 16 << 20);
  addTearDown(sb.free);
  return sb;
}

void main() {
  test('the library is API version 7', () {
    expect(golpo_qjs_api_version(), 7);
    expect(GOLPO_QJS_HOST_VALUE, 2);
  });

  test('a value member is a frozen, read-only string beside functions', () {
    final sb = _sandbox();
    expect(
      sb.defineHost('auth.openSignIn', GOLPO_QJS_HOST_ASYNC),
      GOLPO_QJS_OK,
    );
    expect(
      sb.defineHostValue('auth.callbackUrl', 'golpo-plugin://callback/a.b'),
      GOLPO_QJS_OK,
    );
    expect(sb.installHost(apiVersion: '1.0').code, GOLPO_QJS_OK);
    final r = sb.eval(r'''
      'use strict';
      let threw = false;
      try { host.auth.callbackUrl = 'evil://x'; } catch (e) { threw = e instanceof TypeError; }
      let deleted = false;
      try { deleted = delete host.auth.callbackUrl; } catch (e) { deleted = false; }
      JSON.stringify({
        v: host.auth.callbackUrl, threw, deleted,
        open: typeof host.auth.openSignIn,
        frozen: Object.isFrozen(host.auth),
        keys: Object.keys(host.auth),
      });
    ''');
    expect(r.code, GOLPO_QJS_OK);
    expect(jsonDecode(jsonDecode(r.json!) as String), {
      'v': 'golpo-plugin://callback/a.b',
      'threw': true,
      'deleted': false,
      'open': 'function',
      'frozen': true,
      'keys': ['openSignIn', 'callbackUrl'],
    });
  });

  test('values must be printable ASCII within the limit', () {
    final sb = _sandbox();
    for (final bad in ['a\nb', 'café', '\u0000', 'x' * 257, 'tab\there']) {
      expect(
        sb.defineHostValue('auth.callbackUrl', bad),
        GOLPO_QJS_E_INVALID_ARGUMENT,
        reason: bad,
      );
    }
    expect(sb.defineHostValue('auth.callbackUrl', 'x' * 256), GOLPO_QJS_OK);
  });

  test('value members follow the name rules and cannot be defined as '
      'functions', () {
    final sb = _sandbox();
    expect(
      sb.defineHost('auth.callbackUrl', GOLPO_QJS_HOST_VALUE),
      GOLPO_QJS_E_INVALID_ARGUMENT,
    );
    expect(sb.defineHostValue('apiVersion', 'x'), GOLPO_QJS_E_INVALID_ARGUMENT);
    expect(
      sb.defineHostValue('PluginError.x', 'x'),
      GOLPO_QJS_E_INVALID_ARGUMENT,
    );
    expect(sb.defineHostValue('auth.callbackUrl', 'x'), GOLPO_QJS_OK);
    expect(
      sb.defineHostValue('auth.callbackUrl', 'y'),
      GOLPO_QJS_E_INVALID_ARGUMENT,
    );
    expect(
      sb.defineHost('auth', GOLPO_QJS_HOST_ASYNC),
      GOLPO_QJS_E_INVALID_ARGUMENT,
    );
    expect(sb.installHost(apiVersion: '1.0').code, GOLPO_QJS_OK);
    expect(sb.defineHostValue('auth.late', 'x'), GOLPO_QJS_E_STATE);
  });
}
