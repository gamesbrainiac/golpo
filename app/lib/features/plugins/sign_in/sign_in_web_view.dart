import 'dart:async';

import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

/// What the sign-in sheet hears from its web view. Every callback runs on
/// the UI isolate.
final class SignInWebViewEvents {
  const SignInWebViewEvents({
    required this.onNavigationRequest,
    required this.onUrlChanged,
    required this.onLoading,
    required this.onLoadFailed,
  });

  /// A navigation is about to be sent; return true to load it. Called for
  /// every main-frame navigation (links, form posts, redirects, pop-ups
  /// opened in place) and, where the platform reports them, subframes.
  final FutureOr<bool> Function(String url, {required bool isMainFrame})
  onNavigationRequest;

  /// The page's URL changed (a load started or finished, a redirect, a
  /// history change by the page's own script).
  final void Function(String url) onUrlChanged;

  /// A main-frame load started (true) or ended (false).
  final void Function(bool loading) onLoading;

  /// The main frame failed to load (network, TLS: always refused, never
  /// bypassed).
  final void Function() onLoadFailed;
}

/// One isolated sign-in web view. The app's is [PlatformSignInWebView]
/// (`sign_in_platform_web_view.dart`); widget tests use a fake.
///
/// An implementation must not add any JavaScript channel, message
/// handler, user script or console hook, and must never run JavaScript of
/// its own in the page (`test/features/plugins/sign_in/
/// sign_in_source_test.dart` checks the app's source for it).
abstract interface class SignInWebView {
  /// The view to show in the sheet.
  Widget build(BuildContext context);

  /// Loads [url] in the main frame.
  Future<void> load(Uri url);

  Future<bool> canGoBack();

  Future<void> goBack();

  Future<void> reload();

  /// The main frame's current URL, if any.
  Future<String?> currentUrl();

  /// Releases the view (the sheet closed).
  void dispose();
}

/// Makes [SignInWebView]s and owns the data store they share.
///
/// The app has no other web view, so the platform's default web data store
/// belongs to sign-in alone; [wipe] empties it (cookies, caches, local and
/// session storage, IndexedDB, service workers) before every sheet and
/// after it, so nothing is shared with an earlier sheet, another plugin or
/// the system browser.
abstract interface class SignInWebViewHost {
  SignInWebView create(SignInWebViewEvents events);

  /// Empties the web data store. Completes when done; throws when the
  /// platform could not do it (the sheet then refuses to open).
  Future<void> wipe();

  /// The cookies the web view would send to [origin] now, `HttpOnly` ones
  /// included, named [names] only.
  Future<List<SignInCapturedCookie>> cookies(Uri origin, Set<String> names);
}
