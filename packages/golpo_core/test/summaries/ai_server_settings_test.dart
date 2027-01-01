/// The token and the address it belongs to (add-book-summaries D3).
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/ai_server_rig.dart';

const _home = 'http://nas.local:11434/v1';
const _secret = 'sk-very-secret';

void main() {
  late FakeAiServerStore store;
  late AiServerSettings settings;

  setUp(() async {
    store = FakeAiServerStore();
    settings = AiServerSettings(store);
    await settings.setAddress(_home);
    await settings.setToken(_secret);
    await settings.giveConsent(AiServerAddress.parse(_home));
  });

  Future<String?> header() async =>
      (await settings.token())?.headerFor((await settings.address())!);

  test('the token comes back for its own address', () async {
    expect(await header(), 'Bearer $_secret');
  });

  for (final (what, next) in [
    ('scheme', 'https://nas.local:11434/v1'),
    ('host', 'http://other.local:11434/v1'),
    ('port', 'http://nas.local:1234/v1'),
  ]) {
    test('another $what removes the token and the consent for good', () async {
      await settings.setAddress(next);
      expect((store.token, store.consent), (null, null));
      await settings.setAddress(_home);
      expect(await header(), isNull);
      expect(await settings.consent(), isNull);
    });

    test('a token never fits an address with another $what', () {
      final token = AiServerToken.parse(_secret, AiServerAddress.parse(_home));
      expect(token.headerFor(AiServerAddress.parse(next)), isNull);
      final consent = AiServerConsent.givenFor(AiServerAddress.parse(_home));
      expect(consent.covers(AiServerAddress.parse(next)), isFalse);
    });
  }

  test('another path, and the default port written out, keep it', () async {
    await settings.setAddress('http://nas.local:11434/api/v1/');
    expect(await settings.consent(), isNotNull);
    expect(await header(), 'Bearer $_secret');
    await settings.setAddress('https://ai.example/v1');
    await settings.setToken(_secret);
    await settings.setAddress('https://ai.example:443/v1');
    expect(await header(), 'Bearer $_secret');
  });

  test('an address that is refused changes nothing', () async {
    await expectLater(
      settings.setAddress('http://8.8.8.8/v1'),
      throwsA(failsWith(AiServerFailure.needsHttps)),
    );
    expect(store.address, _home);
    expect(await header(), 'Bearer $_secret');
  });

  test('there is no consent until the user gives it', () async {
    store.consent = null;
    expect(await settings.consent(), isNull);
    store.consent = 'damaged';
    expect(await settings.consent(), isNull);
  });

  test('a consent for an address that was changed meanwhile is none', () async {
    final shown = (await settings.address())!;
    await settings.setAddress('http://other.local:11434/v1');
    await settings.giveConsent(shown);
    expect(await settings.consent(), isNull);
  });

  test('a stored address changed behind our back gets neither', () async {
    store.address = 'http://other.local:11434/v1';
    expect(await settings.consent(), isNull);
    expect(await settings.token(), isNull);
    store.address = 'damaged';
    expect(await settings.address(), isNull);
    expect(await settings.token(), isNull);
  });

  test('a damaged stored token is no token', () async {
    for (final damaged in [
      '',
      _secret,
      '[]',
      '{"origin":"http://nas.local:11434"}',
      r'{"origin":"http://nas.local:11434","token":"a\r\nX: 1"}',
    ]) {
      store.token = damaged;
      expect(await settings.token(), isNull, reason: damaged);
    }
  });

  test(
    'an empty token removes it, and removing the server removes all',
    () async {
      await settings.setToken('');
      expect(store.token, isNull);
      await settings.setToken(_secret);
      await settings.remove();
      expect((store.address, store.token, store.consent), (null, null, null));
      await expectLater(
        settings.setToken(_secret),
        throwsA(failsWith(AiServerFailure.invalidAddress)),
      );
    },
  );

  test(
    'a token with a line break or another odd character is refused',
    () async {
      for (final bad in [
        'a\r\nX-Injected: 1',
        'a\nb',
        'a\rb',
        '$_secret\n',
        '\n$_secret',
        'a b',
        'a\tb',
        'a\u0000b',
        'ä',
        'a\u2028b',
        'a' * 9000,
      ]) {
        await expectLater(
          settings.setToken(bad),
          throwsA(
            failsWith(AiServerFailure.invalidToken).having(
              (e) => '$e ${e.failure.message}',
              'text',
              isNot(contains(_secret)),
            ),
          ),
        );
      }
      expect(await header(), 'Bearer $_secret');
    },
  );

  test('no toString shows the token', () async {
    expect('${await settings.token()}', isNot(contains(_secret)));
    expect('$settings', isNot(contains(_secret)));
    expect('${await settings.consent()}', isNot(contains('nas')));
  });

  group('a public https address', () {
    const typed = 'https://ai.example/v1';
    final address = AiServerAddress.parse(typed);

    setUp(() async {
      await settings.setAddress(typed);
      await settings.setToken(_secret);
      await settings.giveConsent(address);
    });

    test('is the same whatever the path and the way it is written', () {
      final token = AiServerToken.parse(_secret, address);
      final consent = AiServerConsent.givenFor(address);
      for (final same in [
        'https://ai.example',
        'https://ai.example/',
        'https://ai.example/v1/',
        'https://ai.example/v1/x',
        'https://AI.Example/v1',
        'https://ai.example:443/v1',
        'HTTPS://ai.example:443',
      ]) {
        final next = AiServerAddress.parse(same);
        expect(token.headerFor(next), 'Bearer $_secret', reason: same);
        expect(consent.covers(next), isTrue, reason: same);
      }
    });

    test('gives neither token nor consent to one that looks like it', () {
      final token = AiServerToken.parse(_secret, address);
      final consent = AiServerConsent.givenFor(address);
      for (final other in [
        'http://192.168.1.20/v1',
        'https://ai.example.evil.example/v1',
        'https://ai-example/v1',
        'https://evil.ai.example/v1',
        'https://ai.example:8443/v1',
        'http://ai.example/v1',
        'https://example/v1',
      ]) {
        final next = AiServerAddress.parse(other);
        expect(token.headerFor(next), isNull, reason: other);
        expect(consent.covers(next), isFalse, reason: other);
      }
    });

    test('keeps its consent after a restart, and loses it when it is '
        'withdrawn', () async {
      expect(store.consent, address.origin);
      // A new object over the same storage.
      expect(await AiServerSettings(store).consent(), isNotNull);
      await store.writeConsent(null);
      expect(await settings.consent(), isNull);
    });

    test(
      'has no consent when what is stored is more than its origin',
      () async {
        for (final stored in [
          '${address.origin}#by=someone',
          '${address.origin}/',
          ' ${address.origin}',
        ]) {
          store.consent = stored;
          expect(await settings.consent(), isNull, reason: stored);
        }
      },
    );
  });
}
