// A plugin that answers `getDownload` with a descriptor the host refuses
// still owns the title (task 3.37): the probe says verified, so the download
// step shows the rejection sentence instead of "unverified".
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_ports.dart';
import 'package:golpo_core/golpo_core.dart';

final class _Answer implements EntitlementPort {
  _Answer(this.answer);
  final EntitlementAnswer answer;

  @override
  Future<EntitlementAnswer> verify(
    PluginTitle title,
    CancelToken cancel,
  ) async => answer;
}

const _title = PluginTitle(
  pluginId: 'mock-store',
  pluginName: 'Mock Store',
  sourceId: 'dracula',
);

Future<EntitlementAnswer> _probe(EntitlementAnswer inner) =>
    DescriptorRejectionOwnsTitle(_Answer(inner)).verify(_title, CancelToken());

void main() {
  for (final reason in ['invalid-descriptor', 'unsupported-cipher']) {
    test('a refused descriptor ($reason) counts as owned', () async {
      expect(
        await _probe(EntitlementUnknown('plugin-fault', reason: reason)),
        isA<EntitlementVerified>(),
      );
    });
  }

  test('other failures pass through unchanged', () async {
    const network = EntitlementUnknown('network');
    expect(await _probe(network), same(network));
    const crash = EntitlementUnknown('plugin-fault', reason: 'crashed');
    expect(await _probe(crash), same(crash));
    const denied = EntitlementDenied();
    expect(await _probe(denied), same(denied));
  });
}
