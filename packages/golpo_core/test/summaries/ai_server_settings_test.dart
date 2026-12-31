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

  group('the consent of a company', () {
    final openAi = AiCompany.openAi.address;
    const oldForm = 'https://api.openai.com:443';

    test(
      'an old consent for an own server at its origin is asked again',
      () async {
        // What the first version wrote: the origin alone, as an own server.
        await settings.setAddress(AiCompany.openAi.baseAddress);
        store.consent = oldForm;
        expect(await settings.consent(), isNull);
        expect(
          const AiServerConsent.consentFromStored(oldForm).covers(openAi),
          isFalse,
        );
      },
    );

    test('an old consent for an own server elsewhere stays valid', () async {
      final own = AiServerAddress.parse('https://ai.example/v1');
      await settings.setAddress('https://ai.example/v1');
      store.consent = own.origin;
      expect(await settings.consent(), isNotNull);
      await settings.giveConsent(own);
      expect(store.consent, own.origin);
    });

    test('the consent given for a company survives a restart', () async {
      await settings.setAddress(AiCompany.openAi.baseAddress);
      await settings.giveConsent(openAi);
      expect(store.consent, isNot(oldForm));
      expect(store.consent, contains('openai'));
      // A new object over the same storage.
      expect(await AiServerSettings(store).consent(), isNotNull);
      // It is no consent for another company, or for an own server at the
      // same origin written in the old form.
      expect(
        AiServerConsent.consentFromStored(store.consent!)
            .covers(AiCompany.groq.address),
        isFalse,
      );
    });

    test(
      'a company address with another path is covered by its consent',
      () async {
        await settings.setAddress(AiCompany.openAi.baseAddress);
        await settings.giveConsent(openAi);
        expect(
          AiServerConsent.givenFor(openAi)
              .covers(AiServerAddress.parse('https://api.openai.com/other')),
          isTrue,
        );
      },
    );

    test('withdrawing removes it, and the address change does too', () async {
      await settings.setAddress(AiCompany.openAi.baseAddress);
      await settings.giveConsent(openAi);
      await store.writeConsent(null);
      expect(await settings.consent(), isNull);
      await settings.giveConsent(openAi);
      await settings.setAddress(AiCompany.groq.baseAddress);
      expect((store.consent, await settings.consent()), (null, null));
    });
  });
}
