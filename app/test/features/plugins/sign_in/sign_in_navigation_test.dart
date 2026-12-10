// The strict navigation policy of the sign-in web view and its domain bar
// (task 4.8; design D7).
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_navigation.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../../../support/sign_in_harness.dart';

SignInSheetRequest _request() {
  final manifest = signInTestManifest(
    signIn: ['accounts.example.org', 'login.example.co.uk'],
  );
  return SignInSheetRequest(
    pluginId: manifest.id,
    pluginName: manifest.name,
    startUrl: Uri.parse('https://accounts.example.org/'),
    callback: SignInCallbackAddress(manifest.id, flavour: SignInFlavour.open),
    domains: SignInDomains.fromManifest(manifest),
    cookieNames: const ['session'],
  );
}

void main() {
  const policy = SignInNavigationPolicy.strict;
  final request = _request();

  SignInNavigationDecision main(String url) =>
      policy.decide(request, url, isMainFrame: true);
  SignInNavigationDecision sub(String url) =>
      policy.decide(request, url, isMainFrame: false);

  test('the exact callback completes, in the main frame only', () {
    const url = 'golpo-open-plugin://callback/org.example.store?code=1#s';
    expect(main(url), isA<SignInNavigationComplete>());
    expect((main(url) as SignInNavigationComplete).callbackUrl, url);
    expect(sub(url), isA<SignInNavigationRefuse>());
  });

  test('https loads anywhere; other schemes never do', () {
    for (final url in [
      'https://accounts.example.org/login',
      'https://accounts.google.com/o/oauth2/auth?x=1',
      'https://appleid.apple.com/auth/authorize',
      'https://accounts.example.org:8443/login',
    ]) {
      expect(main(url), isA<SignInNavigationAllow>(), reason: url);
    }
    for (final url in [
      'http://accounts.example.org/',
      'HTTP://accounts.example.org/',
      'ftp://x.example/',
      'ws://x.example/',
      'wss://x.example/',
      'file:///data/data/me.nafiulis.golpo/',
      'content://media/external',
      'intent://x#Intent;end',
      'android-app://com.example/https/x',
      'itms-apps://apps.apple.com/app/id1',
      'sms:123',
      'mailto:a@b.c',
      'about:blank',
      'about:srcdoc',
      'data:text/html,x',
      'blob:https://accounts.example.org/1',
      'javascript:void(0)',
      'golpo-open-plugin://callback/org.example.other',
      'golpo-open-plugin://evil/org.example.store',
      'golpo-plugin://callback/org.example.store',
      'https://user:pw@accounts.example.org/',
      'https://accounts.example.org\\.evil.example/',
      'https://accounts.example.org/\n',
      'https:// accounts.example.org/',
      'https:///nohost',
      'not a url',
      '',
    ]) {
      expect(main(url), isA<SignInNavigationRefuse>(), reason: url);
    }
  });

  test('subframes may also be blank', () {
    expect(sub('about:blank'), isA<SignInNavigationAllow>());
    expect(sub('about:srcdoc'), isA<SignInNavigationAllow>());
    expect(sub('https://www.recaptcha.net/'), isA<SignInNavigationAllow>());
    expect(sub('data:text/html,x'), isA<SignInNavigationRefuse>());
  });

  test('cookies are read from the declared sign-in domains only', () {
    expect(policy.cookieOrigins(request).map((u) => u.toString()), [
      'https://accounts.example.org/',
      'https://login.example.co.uk/',
    ]);
  });

  test('the domain bar shows the registrable domain, the host and whether '
      'it is a sign-in domain', () {
    expect(
      policy.domainBar(request, 'https://accounts.example.org/x?token=secret'),
      const SignInDomainBarState(
        domain: 'example.org',
        host: 'accounts.example.org',
        secure: true,
        onSignInDomain: true,
      ),
    );
    expect(
      policy.domainBar(request, 'https://login.example.co.uk/'),
      const SignInDomainBarState(
        domain: 'example.co.uk',
        host: 'login.example.co.uk',
        secure: true,
        onSignInDomain: true,
      ),
    );
    expect(
      policy.domainBar(request, 'https://example.org/'),
      const SignInDomainBarState(
        domain: 'example.org',
        host: 'example.org',
        secure: true,
        onSignInDomain: false,
      ),
      reason: 'the apex of a sign-in host is not a sign-in host',
    );
    expect(
      policy.domainBar(request, 'https://accounts.example.org.evil.example/'),
      const SignInDomainBarState(
        domain: 'evil.example',
        host: 'accounts.example.org.evil.example',
        secure: true,
        onSignInDomain: false,
      ),
    );
    expect(
      policy.domainBar(request, 'https://user.github.io/'),
      const SignInDomainBarState(
        domain: 'user.github.io',
        host: 'user.github.io',
        secure: true,
        onSignInDomain: false,
      ),
      reason: 'private public suffixes count',
    );
    expect(
      policy.domainBar(request, null),
      const SignInDomainBarState.unknown(),
    );
    expect(
      policy.domainBar(request, 'about:blank'),
      const SignInDomainBarState.unknown(),
    );
  });

  test('the domain bar never shows the query', () {
    final bar = policy.domainBar(
      request,
      'https://accounts.example.org/cb?code=secret-code',
    );
    expect('$bar', isNot(contains('secret-code')));
  });
}
