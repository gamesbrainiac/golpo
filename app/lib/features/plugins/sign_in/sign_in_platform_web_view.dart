import 'dart:async';

import 'package:flutter/services.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_web_view.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

/// The app's own platform channel for the sign-in web data store
/// (`AppDelegate.swift`, `MainActivity.kt`): `wipe` empties the default web
/// data store; `cookies` returns the cookies for one URL with their
/// attributes (`HttpOnly` included), which `webview_flutter` does not
/// expose (its Android reader also cuts values that contain `=`).
const signInStoreChannel = MethodChannel('me.nafiulis.golpo/sign_in_store');

/// [SignInWebViewHost] over `webview_flutter` and [signInStoreChannel].
final class PlatformSignInWebViewHost implements SignInWebViewHost {
  const PlatformSignInWebViewHost({this.channel = signInStoreChannel});

  final MethodChannel channel;

  @override
  SignInWebView create(SignInWebViewEvents events) =>
      PlatformSignInWebView(events);

  @override
  Future<void> wipe() async {
    final ok = await channel.invokeMethod<bool>('wipe');
    if (ok != true) throw StateError('the web data store was not wiped');
  }

  @override
  Future<List<SignInCapturedCookie>> cookies(
    Uri origin,
    Set<String> names,
  ) async {
    final raw = await channel.invokeListMethod<Object?>('cookies', {
      'url': origin.toString(),
    });
    final out = <SignInCapturedCookie>[];
    for (final item in raw ?? const <Object?>[]) {
      if (item is! Map) continue;
      final name = item['name'];
      final value = item['value'];
      if (name is! String || value is! String || !names.contains(name)) {
        continue;
      }
      final domain = item['domain'];
      final path = item['path'];
      out.add(
        SignInCapturedCookie(
          host: origin.host,
          name: name,
          value: value,
          domain: domain is String && domain.isNotEmpty ? domain : null,
          path: path is String && path.isNotEmpty ? path : null,
          secure: item['secure'] == true,
          httpOnly: item['httpOnly'] == true,
        ),
      );
    }
    return out;
  }
}

/// One sign-in web view over `webview_flutter`: JavaScript on (login pages
/// need it), and nothing else the page could use to reach the app:
///
/// - no JavaScript channel, user script, console hook or script run by the
///   host;
/// - every navigation goes through [SignInWebViewEvents.onNavigationRequest]
///   before it is sent;
/// - camera, microphone, location and other permission requests are
///   denied; file choosers return nothing (Android; iOS shows its own
///   picker for a file input, which hands the file to the page only);
///   HTTP authentication dialogs are cancelled; TLS errors are never
///   bypassed;
/// - pop-ups are not opened automatically; a link to a new window opens in
///   this view (through the navigation check); downloads are not handled
///   (no download listener or download policy exists);
/// - no file or content URL access (Android), no inspector, no link
///   previews (iOS).
final class PlatformSignInWebView implements SignInWebView {
  PlatformSignInWebView(this.events) {
    final params = WebViewPlatform.instance is WebKitWebViewPlatform
        ? WebKitWebViewControllerCreationParams(
            javaScriptCanOpenWindowsAutomatically: false,
          )
        : const PlatformWebViewControllerCreationParams();
    _controller = WebViewController.fromPlatformCreationParams(
      params,
      onPermissionRequest: (request) => unawaited(request.deny()),
    );
    _ready = _configure();
  }

  final SignInWebViewEvents events;
  late final WebViewController _controller;

  /// Completes once the delegate and settings are in place; nothing loads
  /// before.
  late final Future<void> _ready;

  Future<void> _configure() async {
    final c = _controller;
    await c.setJavaScriptMode(JavaScriptMode.unrestricted);
    await c.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: (request) async {
          final ok = await events.onNavigationRequest(
            request.url,
            isMainFrame: request.isMainFrame,
          );
          return ok ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
        onPageStarted: (url) {
          events
            ..onUrlChanged(url)
            ..onLoading(true);
        },
        onPageFinished: (url) {
          events
            ..onUrlChanged(url)
            ..onLoading(false);
        },
        onUrlChange: (change) {
          final url = change.url;
          if (url != null) events.onUrlChanged(url);
        },
        onWebResourceError: (error) {
          if (error.isForMainFrame ?? true) events.onLoadFailed();
        },
        onHttpAuthRequest: (request) => request.onCancel(),
        onSslAuthError: (error) => unawaited(error.cancel()),
      ),
    );
    final platform = c.platform;
    if (platform is AndroidWebViewController) {
      await platform.setAllowFileAccess(false);
      await platform.setAllowContentAccess(false);
      await platform.setGeolocationEnabled(false);
      await platform.setMediaPlaybackRequiresUserGesture(true);
      await platform.setOnShowFileSelector((_) async => const <String>[]);
      await platform.setGeolocationPermissionsPromptCallbacks(
        onShowPrompt: (_) async =>
            const GeolocationPermissionsResponse(allow: false, retain: false),
      );
    } else if (platform is WebKitWebViewController) {
      await platform.setInspectable(false);
      await platform.setAllowsLinkPreview(false);
      await platform.setAllowsBackForwardNavigationGestures(true);
    }
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _controller);

  @override
  Future<void> load(Uri url) async {
    await _ready;
    await _controller.loadRequest(url);
  }

  @override
  Future<bool> canGoBack() => _controller.canGoBack();

  @override
  Future<void> goBack() => _controller.goBack();

  @override
  Future<void> reload() => _controller.reload();

  @override
  Future<String?> currentUrl() => _controller.currentUrl();

  @override
  void dispose() {
    // The view goes with its widget; the store is wiped by the sheet.
  }
}
