import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  test('each capability names the entry points of the host API spec', () {
    expect(
      {for (final c in PluginCapability.values) c.wireName: c.entryPoints},
      {
        'search': ['search', 'getDetails'],
        'source': ['getDownload'],
        'account': ['signIn', 'signOut', 'getAccount', 'acquire'],
        'metadata': ['lookupMetadata'],
        'progress-sync': ['pushProgress', 'pullProgress'],
        'texts': ['searchTexts', 'getTextDownload'],
      },
    );
  });

  test('required entry points are listed once, in capability order', () {
    expect(
      requiredEntryPoints([
        PluginCapability.texts,
        PluginCapability.search,
        PluginCapability.texts,
      ]),
      ['searchTexts', 'getTextDownload', 'search', 'getDetails'],
    );
    expect(requiredEntryPoints(const []), isEmpty);
  });
}
