/// The fake release server serves packages, redirects and release documents.
library;

import 'dart:convert';

import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import 'fake_release_server.dart';

void main() {
  late FakeReleaseServer server;
  setUp(() async {
    server = await FakeReleaseServer.start();
    addTearDown(server.close);
  });

  Future<SecureHttpResponse> get(String url) => server.harness
      .client(['example.org', fakeApiHost, fakeAssetHost])
      .send(SecureHttpRequest(url));

  test('serves a fixture package through a redirect chain', () async {
    const target = 'https://$fakeAssetHost/o/r/v1/store.golpo';
    server.servePackage(target, 'unsigned-minimal');
    final first = server.redirectChain('https://example.org/dl', 2, target);

    final response = await get(first);

    expect(await response.readBytes(), server.package('unsigned-minimal'));
    expect(response.redirectCount, 2);
    expect(server.requests.map((r) => r.path), [
      '/dl/hop1',
      '/dl/hop2',
      '/o/r/v1/store.golpo',
    ]);
  });

  test('serves a latest-release document', () async {
    server.serveLatestRelease('o', 'r', tag: 'v1.3.0', assets: ['a.golpo']);

    final response = await get(
      'https://$fakeApiHost/repos/o/r/releases/latest',
    );

    final json = jsonDecode(
      utf8.decode(await response.readBytes()),
    ) as Map<String, Object?>;
    expect(json['tag_name'], 'v1.3.0');
    expect(json['assets'], hasLength(1));
  });

  test('can fail the release API', () async {
    server.failApi('o', 'r', 403);

    final response = await get(
      'https://$fakeApiHost/repos/o/r/releases/latest',
    );

    expect(response.statusCode, 403);
  });
}
