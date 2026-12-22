@Timeout(Duration(seconds: 30))
library;

// Task 3.10 of add-search-and-downloads (SRD-310): how a `getDownload`
// failure maps to what a descriptor refresh does.

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

void main() {
  DescriptorFetchError map(GatewayErrorCode code, {String? reason}) =>
      descriptorFetchErrorFor(
        GatewayError(
          code: code,
          pluginId: 'p',
          entryPoint: 'getDownload',
          reason: reason,
          message: 'https://cdn.example/x?sig=secret',
        ),
      );

  test('sign-in and entitlement have their own outcomes', () {
    expect(
      map(GatewayErrorCode.authRequired),
      DescriptorFetchError.authRequired,
    );
    expect(map(GatewayErrorCode.notEntitled), DescriptorFetchError.notEntitled);
  });

  test('the host offline reason is offline; other network errors retry', () {
    expect(
      map(GatewayErrorCode.network, reason: 'offline'),
      DescriptorFetchError.offline,
    );
    expect(map(GatewayErrorCode.network), DescriptorFetchError.transient);
  });

  test('timeouts, crashes and other transient failures retry', () {
    for (final (code, reason) in [
      (GatewayErrorCode.pluginFault, 'timeout'),
      (GatewayErrorCode.pluginFault, 'crashed'),
      (GatewayErrorCode.pluginFault, 'invalid-output'),
      (GatewayErrorCode.rateLimited, null),
      (GatewayErrorCode.unavailable, null),
      (GatewayErrorCode.cancelled, null),
    ]) {
      expect(map(code, reason: reason), DescriptorFetchError.transient);
    }
  });

  test('a plugin that cannot be called is refused', () {
    for (final code in [
      GatewayErrorCode.unsupported,
      GatewayErrorCode.disabled,
      GatewayErrorCode.suspended,
      GatewayErrorCode.notInstalled,
      GatewayErrorCode.invalidArgument,
      GatewayErrorCode.damaged,
      GatewayErrorCode.confirmationRefused,
    ]) {
      expect(map(code), DescriptorFetchError.refused, reason: code.name);
    }
  });

  test('the outcome never carries the plugin message', () {
    final failed = DescriptorFetchFailed(map(GatewayErrorCode.pluginFault));
    expect(failed.toString(), isNot(contains('sig=')));
    expect(failed.toString(), isNot(contains('cdn.example')));
  });
}
