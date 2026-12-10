import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// What the isolated sign-in web view does with one navigation (design D7;
/// task 4.8). Decided in the navigation delegate, before the request is
/// sent.
sealed class SignInNavigationDecision {
  const SignInNavigationDecision();
}

/// Load it.
final class SignInNavigationAllow extends SignInNavigationDecision {
  const SignInNavigationAllow();
}

/// Do not load it; the sheet stays where it is.
final class SignInNavigationRefuse extends SignInNavigationDecision {
  const SignInNavigationRefuse(this.why);

  /// For tests and the host's own diagnostics (never the URL).
  final String why;
}

/// The page reached the plugin's callback address: do not load it, end the
/// sheet with [callbackUrl].
final class SignInNavigationComplete extends SignInNavigationDecision {
  const SignInNavigationComplete(this.callbackUrl);

  final String callbackUrl;
}

/// The rules of the isolated sign-in web view. The product uses
/// [SignInNavigationPolicy.strict]; a test build may pass another policy
/// (the integration test's loopback policy lives under
/// `app/integration_test/` and is never compiled into the app).
abstract interface class SignInNavigationPolicy {
  /// The strict policy: see [StrictSignInNavigationPolicy].
  static const SignInNavigationPolicy strict = StrictSignInNavigationPolicy();

  /// What to do with a navigation to [url] in the main frame or a subframe.
  SignInNavigationDecision decide(
    SignInSheetRequest request,
    String url, {
    required bool isMainFrame,
  });

  /// Where the sheet's cookies are read from when it completes: one origin
  /// per declared sign-in domain.
  List<Uri> cookieOrigins(SignInSheetRequest request);

  /// The domain bar for the page at [url].
  SignInDomainBarState domainBar(SignInSheetRequest request, String? url);
}

/// The product rules:
///
/// - exactly the plugin's callback address in the main frame completes the
///   sheet (a subframe reaching it is refused: an embedded third-party frame
///   must not forge a callback);
/// - `https` without userinfo loads, on any host: identity providers
///   ("Sign in with Google") live elsewhere, and the domain bar shows where
///   the page is; cookies are still read only from the declared sign-in
///   domains;
/// - a subframe may also be `about:blank` or `about:srcdoc` (scripted
///   frames that load nothing);
/// - everything else is refused: `http`, other schemes (`intent:`, `tel:`,
///   `file:`, `data:`, `blob:`, `javascript:`, any app's custom scheme, the
///   callback scheme with another path or another plugin's id), text a URL
///   parser might read two ways (whitespace, control characters,
///   backslashes), and anything unparseable.
final class StrictSignInNavigationPolicy implements SignInNavigationPolicy {
  const StrictSignInNavigationPolicy();

  @override
  SignInNavigationDecision decide(
    SignInSheetRequest request,
    String url, {
    required bool isMainFrame,
  }) {
    if (request.callback.accepts(url)) {
      return isMainFrame
          ? SignInNavigationComplete(url)
          : const SignInNavigationRefuse('callback from a subframe');
    }
    if (!isMainFrame && (url == 'about:blank' || url == 'about:srcdoc')) {
      return const SignInNavigationAllow();
    }
    for (final c in url.codeUnits) {
      if (c <= 0x20 || c == 0x7F || c == 0x5C) {
        return const SignInNavigationRefuse('ambiguous text');
      }
    }
    final uri = Uri.tryParse(url);
    if (uri == null) return const SignInNavigationRefuse('unparseable');
    if (uri.scheme != 'https') {
      return const SignInNavigationRefuse('not https');
    }
    if (uri.userInfo.isNotEmpty || normalizeHostName(uri.host) == null) {
      return const SignInNavigationRefuse('bad authority');
    }
    return const SignInNavigationAllow();
  }

  @override
  List<Uri> cookieOrigins(SignInSheetRequest request) => [
    for (final host in request.domains.hosts) Uri.https(host, '/'),
  ];

  @override
  SignInDomainBarState domainBar(SignInSheetRequest request, String? url) {
    final uri = url == null ? null : Uri.tryParse(url);
    final host = uri == null ? null : normalizeHostName(uri.host);
    if (uri == null || host == null) {
      return const SignInDomainBarState.unknown();
    }
    return SignInDomainBarState(
      domain: registrableDomain(host) ?? host,
      host: host,
      secure: uri.scheme == 'https',
      onSignInDomain: request.domains.allowsHost(host),
    );
  }
}

/// What the host-drawn domain bar shows.
final class SignInDomainBarState {
  const SignInDomainBarState({
    required this.domain,
    required this.host,
    required this.secure,
    required this.onSignInDomain,
  });

  /// Before the first page: nothing to show yet.
  const SignInDomainBarState.unknown()
    : domain = null,
      host = null,
      secure = false,
      onSignInDomain = false;

  /// The page's registrable domain ("example.org"), in A-label form so a
  /// look-alike Unicode name shows as `xn--`; null before the first page.
  final String? domain;

  /// The full host ("accounts.example.org").
  final String? host;

  /// Whether the page was loaded over `https` (the only scheme the strict
  /// policy loads, so a lock is always shown in the product).
  final bool secure;

  /// Whether the page is on one of the plugin's declared sign-in domains.
  final bool onSignInDomain;

  @override
  bool operator ==(Object other) =>
      other is SignInDomainBarState &&
      other.domain == domain &&
      other.host == host &&
      other.secure == secure &&
      other.onSignInDomain == onSignInDomain;

  @override
  int get hashCode => Object.hash(domain, host, secure, onSignInDomain);

  @override
  String toString() =>
      'SignInDomainBarState($host, secure: $secure, '
      'onSignInDomain: $onSignInDomain)';
}
