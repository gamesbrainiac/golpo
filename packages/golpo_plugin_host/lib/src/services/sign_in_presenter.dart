/// The seam between the sign-in service and the app's sign-in sheet (design
/// D7: "called from golpo_plugin_host through an injected SignInPresenter
/// interface so the host package stays testable without Flutter UI").
///
/// The service validates everything before a presenter is asked
/// ([SignInSheetRequest] only ever holds checked values) and checks again
/// what a presenter hands back ([SignInSheetResult]): a presenter that
/// returns another plugin's callback, a look-alike address, undeclared
/// cookies or cookies of other hosts has them refused or dropped by the
/// service. The app's presenters live in `app/lib/features/plugins/sign_in/`.
library;

import 'package:golpo_core/golpo_core.dart';

import 'sign_in_callback.dart';

/// How the sheet shows the store's page.
enum SignInMode {
  /// The platform's authentication session (ASWebAuthenticationSession on
  /// iOS, a Custom Tab on Android): the app never sees the page, only the
  /// callback comes back. Used when no cookie is requested.
  systemSession,

  /// The app's isolated in-app web view (non-persistent, no script
  /// channels, host-drawn domain bar), needed to read named cookies.
  isolatedWebView,
}

/// One sign-in sheet to show. Every field was checked by the service.
final class SignInSheetRequest {
  SignInSheetRequest({
    required this.pluginId,
    required this.pluginName,
    required this.startUrl,
    required this.callback,
    required this.domains,
    required List<String> cookieNames,
  }) : cookieNames = List.unmodifiable(cookieNames);

  /// The verified manifest id.
  final String pluginId;

  /// The plugin's display name from its installed manifest (the sheet's
  /// title says "Sign in to" this name).
  final String pluginName;

  /// The page to open: `https`, port 443, its host one of [domains] (the
  /// canonical host that was checked).
  final Uri startUrl;

  /// The only address that completes the sheet ([SignInCallbackAddress
  /// .accepts]); every other navigation to its scheme is refused.
  final SignInCallbackAddress callback;

  /// The plugin's declared sign-in domains: the domain bar marks pages on
  /// them, and only their cookies are captured.
  final SignInDomains domains;

  /// The cookie names to capture on [domains] when the sheet completes
  /// (empty: capture nothing, and [mode] is the system session).
  final List<String> cookieNames;

  /// [SignInMode.systemSession] when no cookie is requested.
  SignInMode get mode => cookieNames.isEmpty
      ? SignInMode.systemSession
      : SignInMode.isolatedWebView;

  /// Ids and hosts only: never the URL's query.
  @override
  String toString() =>
      'SignInSheetRequest($pluginId, ${startUrl.host}, ${mode.name})';
}

/// A cookie a presenter read from the sheet's own cookie store when the
/// sheet completed. [host] is the sign-in domain it was read for.
final class SignInCapturedCookie {
  const SignInCapturedCookie({
    required this.host,
    required this.name,
    required this.value,
    this.domain,
    this.path,
    this.secure = false,
    this.httpOnly = false,
  });

  /// The sign-in domain the cookie would be sent to.
  final String host;
  final String name;
  final String value;

  /// The cookie's `Domain` (null: host-only or not reported).
  final String? domain;

  /// The cookie's `Path` (null: not reported).
  final String? path;
  final bool secure;
  final bool httpOnly;

  /// Names and hosts only, never the value.
  @override
  String toString() => 'SignInCapturedCookie($name; $host)';
}

/// How a sheet ended.
sealed class SignInSheetResult {
  const SignInSheetResult();
}

/// The page navigated to the callback address.
final class SignInSheetCompleted extends SignInSheetResult {
  const SignInSheetCompleted({
    required this.callbackUrl,
    this.cookies = const [],
  });

  /// The navigation's URL, with its query and fragment.
  final String callbackUrl;

  /// The cookies read for the request's names on its domains.
  final List<SignInCapturedCookie> cookies;

  @override
  String toString() => 'SignInSheetCompleted(${cookies.length} cookies)';
}

/// The user closed the sheet (close button, back, swipe, system
/// dismissal), or the sheet was closed because the request was cancelled.
final class SignInSheetCancelled extends SignInSheetResult {
  const SignInSheetCancelled();
}

/// No sheet could be shown (no window, the platform session failed to
/// start, the platform lacks a capability the mode needs).
final class SignInSheetUnavailable extends SignInSheetResult {
  const SignInSheetUnavailable(this.detail);

  /// For the host's log; never shown to the plugin.
  final String detail;

  @override
  String toString() => 'SignInSheetUnavailable($detail)';
}

/// Shows sign-in sheets. The app supplies one; tests use a fake.
abstract interface class SignInPresenter {
  /// Shows [request]'s sheet and completes when it ends. When [close]
  /// completes (the call was cancelled or reached its user-wait cap), the
  /// presenter closes the sheet at once and completes with
  /// [SignInSheetCancelled]. The service shows one sheet at a time.
  Future<SignInSheetResult> present(
    SignInSheetRequest request, {
    required Future<void> close,
  });
}
