import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_navigation.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_platform_web_view.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_system_session.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_warning_sheet.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_web_view.dart';
import 'package:golpo/shell/root_navigator.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

/// The navigator the sign-in sheet is pushed on: the app router's root
/// navigator (design W6). Without a mounted navigator every sheet is
/// [SignInSheetUnavailable].
final signInNavigatorKeyProvider = Provider<GlobalKey<NavigatorState>?>(
  (ref) => ref.watch(rootNavigatorKeyProvider),
);

/// The platform authentication session (system-session mode).
final systemAuthSessionProvider = Provider<SystemAuthSession>(
  (ref) => const PlatformSystemAuthSession(),
);

/// The isolated web view and its data store (web-view mode).
final signInWebViewHostProvider = Provider<SignInWebViewHost>(
  (ref) => const PlatformSignInWebViewHost(),
);

/// The app's [SignInPresenter]. The wiring task passes it to the host's
/// `SignInService(presenter: ...)` and routes `hostMembers` of that service
/// through the runtime's dispatcher.
final signInSheetControllerProvider = Provider<SignInSheetController>(
  (ref) => SignInSheetController(
    navigatorKey: () => ref.read(signInNavigatorKeyProvider),
    systemSession: ref.watch(systemAuthSessionProvider),
    webViewHost: ref.watch(signInWebViewHostProvider),
  ),
);

/// How [request]'s sheet is shown on [platform]: [SignInSheetRequest.mode]
/// (the system session unless cookies are requested), except in a
/// development build (`GOLPO_DEV_HOSTS`, add-reference-plugins design D9
/// point 3; task 4.19) on Android, which always uses the isolated in-app
/// web view: a Custom Tab runs in Chrome, which trusts only Chrome's own
/// store and never the development CA of the app's debug network security
/// configuration. iOS keeps the system session (the simulator keychain
/// holds the CA). Without the define the branch is dead code.
SignInMode signInModeFor(SignInSheetRequest request, TargetPlatform platform) {
  if (golpoDevHosts && platform == TargetPlatform.android) {
    return SignInMode.isolatedWebView;
  }
  return request.mode;
}

/// Shows sign-in sheets for `host.auth.openSignIn` (design D7; task 4.8):
/// the [SignInPresenter] the host package calls.
///
/// - [warnUnverified]: the host-owned [SignInWarningSheet] the service
///   shows before every sheet of an unverified plugin (task 4.21).
///
/// The mode is [signInModeFor] the running platform.
///
/// - [SignInMode.systemSession]: the platform's ephemeral authentication
///   session; the result is the callback URL the platform returns (the
///   host service checks it is exactly this plugin's address).
/// - [SignInMode.isolatedWebView]: the store is wiped, the [SignInSheet] is
///   pushed full height on the root navigator, and when the page reaches
///   the callback the requested cookies are read from the declared
///   sign-in domains only; the store is wiped again however the sheet
///   ends. If the store cannot be wiped the sheet does not open
///   ([SignInSheetUnavailable]): isolation is never weakened silently.
///
/// One sheet at a time: a second [present] while one is showing is
/// [SignInSheetUnavailable] (the host service already refuses it first).
class SignInSheetController implements SignInPresenter {
  SignInSheetController({
    required this.navigatorKey,
    required this.systemSession,
    required this.webViewHost,
    this.policy = SignInNavigationPolicy.strict,
    this.warningArmDelay = signInWarningArmDelay,
  });

  /// The navigator to push on (read when a sheet opens).
  final GlobalKey<NavigatorState>? Function() navigatorKey;
  final SystemAuthSession systemSession;
  final SignInWebViewHost webViewHost;

  /// The navigation rules of the web view ([SignInNavigationPolicy.strict]
  /// in the app).
  final SignInNavigationPolicy policy;

  /// How long "Continue to sign in" on the unverified-plugin warning stays
  /// disabled after the warning appears.
  final Duration warningArmDelay;

  bool _showing = false;

  /// Whether a sheet (or the unverified-plugin warning) is showing now.
  bool get isShowing => _showing;

  /// Shows the [SignInWarningSheet] on the root navigator (task 4.21). The
  /// host service calls this before every sheet of a plugin that is not
  /// first-party and opens the sheet only after
  /// [SignInWarningChoice.continueToSignIn].
  @override
  Future<SignInWarningChoice> warnUnverified(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async {
    if (_showing) return SignInWarningChoice.unavailable;
    final navigator = navigatorKey()?.currentState;
    if (navigator == null || !navigator.mounted) {
      return SignInWarningChoice.unavailable;
    }
    _showing = true;
    var continued = false;
    try {
      await showModalBottomSheet<void>(
        context: navigator.context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => SignInWarningSheet(
          request: request,
          close: close,
          armDelay: warningArmDelay,
          onContinue: () => continued = true,
        ),
      );
    } on Object {
      return SignInWarningChoice.cancel;
    } finally {
      _showing = false;
    }
    return continued
        ? SignInWarningChoice.continueToSignIn
        : SignInWarningChoice.cancel;
  }

  @override
  Future<SignInSheetResult> present(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async {
    if (_showing) {
      return const SignInSheetUnavailable('another sheet is showing');
    }
    _showing = true;
    try {
      return switch (signInModeFor(request, defaultTargetPlatform)) {
        SignInMode.systemSession => await _system(request, close),
        SignInMode.isolatedWebView => await _webView(request, close),
      };
    } finally {
      _showing = false;
    }
  }

  Future<SignInSheetResult> _system(
    SignInSheetRequest request,
    Future<void> close,
  ) async {
    var closed = false;
    unawaited(
      close.then((_) {
        closed = true;
        return systemSession.cancel();
      }),
    );
    final outcome = await systemSession.authenticate(
      request.startUrl,
      request.callback.flavour.scheme,
    );
    if (closed) return const SignInSheetCancelled();
    return switch (outcome) {
      SystemAuthCompleted(:final url) => SignInSheetCompleted(callbackUrl: url),
      SystemAuthCancelled() => const SignInSheetCancelled(),
      SystemAuthFailed(:final code) => SignInSheetUnavailable(
        'system session failed ($code)',
      ),
    };
  }

  Future<SignInSheetResult> _webView(
    SignInSheetRequest request,
    Future<void> close,
  ) async {
    final navigator = navigatorKey()?.currentState;
    if (navigator == null || !navigator.mounted) {
      return const SignInSheetUnavailable('no navigator');
    }
    try {
      await webViewHost.wipe();
    } on Object {
      return const SignInSheetUnavailable('the web data store was not wiped');
    }
    if (!navigator.mounted) {
      return const SignInSheetUnavailable('no navigator');
    }
    SignInSheetFinish? finish;
    try {
      await showModalBottomSheet<void>(
        context: navigator.context,
        isScrollControlled: true,
        useSafeArea: true,
        enableDrag: false,
        showDragHandle: false,
        builder: (_) => FractionallySizedBox(
          heightFactor: 1,
          child: SignInSheet(
            request: request,
            webViewHost: webViewHost,
            policy: policy,
            close: close,
            onFinish: (f) => finish ??= f,
          ),
        ),
      );
      final reached = finish;
      if (reached is! SignInSheetReachedCallback) {
        return const SignInSheetCancelled();
      }
      final cookies = await _readCookies(request);
      return SignInSheetCompleted(callbackUrl: reached.url, cookies: cookies);
    } on Object {
      return const SignInSheetCancelled();
    } finally {
      try {
        await webViewHost.wipe();
      } on Object {
        // Wiped again before the next sheet opens; that wipe must succeed.
      }
    }
  }

  Future<List<SignInCapturedCookie>> _readCookies(
    SignInSheetRequest request,
  ) async {
    final names = request.cookieNames.toSet();
    final out = <SignInCapturedCookie>[];
    for (final origin in policy.cookieOrigins(request)) {
      for (final c in await webViewHost.cookies(origin, names)) {
        if (names.contains(c.name)) out.add(c);
      }
    }
    return out;
  }
}
