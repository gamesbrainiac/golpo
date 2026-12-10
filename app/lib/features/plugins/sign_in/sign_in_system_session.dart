import 'package:flutter/services.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:flutter_web_auth_2_platform_interface/flutter_web_auth_2_platform_interface.dart';

/// How a platform authentication session ended.
sealed class SystemAuthOutcome {
  const SystemAuthOutcome();
}

/// The browser navigated to the callback scheme; [url] is that navigation.
final class SystemAuthCompleted extends SystemAuthOutcome {
  const SystemAuthCompleted(this.url);

  final String url;

  @override
  String toString() => 'SystemAuthCompleted';
}

/// The user closed the browser sheet (or returned to the app without
/// finishing, Android).
final class SystemAuthCancelled extends SystemAuthOutcome {
  const SystemAuthCancelled();
}

/// The session could not start (no browser, platform error).
final class SystemAuthFailed extends SystemAuthOutcome {
  const SystemAuthFailed(this.code);

  /// The platform's error code, for the host's log.
  final String code;
}

/// The platform's authentication session: ASWebAuthenticationSession on
/// iOS, an Auth Tab or Custom Tab on Android. The page runs in the system
/// browser; the app sees only the callback.
abstract interface class SystemAuthSession {
  /// Opens [url] and waits for a navigation to [callbackScheme].
  Future<SystemAuthOutcome> authenticate(Uri url, String callbackScheme);

  /// Ends a waiting [authenticate] as cancelled where the platform allows:
  /// Android fails the pending call at once (the tab stays until the user
  /// leaves it); iOS cannot close the system sheet from the app, so the
  /// call ends when the user closes it.
  Future<void> cancel();
}

/// [SystemAuthSession] over `flutter_web_auth_2`, ephemeral where the
/// platform offers it: iOS `prefersEphemeralWebBrowserSession` (no cookies
/// shared with Safari, no "wants to sign in" prompt reuse) and Android
/// ephemeral Custom Tabs on browsers that support them.
final class PlatformSystemAuthSession implements SystemAuthSession {
  const PlatformSystemAuthSession();

  @override
  Future<SystemAuthOutcome> authenticate(Uri url, String callbackScheme) async {
    try {
      final result = await FlutterWebAuth2.authenticate(
        url: url.toString(),
        callbackUrlScheme: callbackScheme,
        options: const FlutterWebAuth2Options(preferEphemeral: true),
      );
      return SystemAuthCompleted(result);
    } on PlatformException catch (e) {
      return e.code == 'CANCELED'
          ? const SystemAuthCancelled()
          : SystemAuthFailed(e.code);
    }
  }

  @override
  Future<void> cancel() =>
      FlutterWebAuth2Platform.instance.clearAllDanglingCalls();
}
