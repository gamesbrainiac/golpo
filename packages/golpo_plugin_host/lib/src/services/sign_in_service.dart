/// `host.auth.openSignIn` (task 4.8 of add-plugin-runtime; plugin-host-api
/// spec, "Host-mediated sign-in flow"; design D7).
///
/// `host.auth.openSignIn({ url, captureCookies })` opens the host-owned
/// sign-in sheet through the app's [SignInPresenter] and resolves with
/// `{ callbackUrl, cookies }` once the page navigates to the plugin's own
/// `host.auth.callbackUrl` ([SignInCallbackAddress]).
///
/// **Arguments** (checked before any UI appears; a wrong shape is
/// `plugin-fault` reason `invalid-argument`):
///
/// - exactly one argument, an object whose only keys are `url` and
///   `captureCookies`;
/// - `url`: a string of at most [signInMaxUrlChars] characters. It must be
///   `https`, port 443, without userinfo, on one of the manifest's
///   `permissions.signIn` hosts exactly ([SignInDomains.checkedUri], the
///   rules of PLG-118); otherwise `plugin-fault` reason
///   `sign-in-domain-not-allowed` and no sheet opens;
/// - `captureCookies` (optional; absent, null or a list): at most
///   [signInMaxCookieNames] distinct cookie names, each an RFC 6265 token
///   of at most [signInMaxCookieNameChars] characters. The names apply to
///   every declared sign-in domain (the manifest declares hosts, not
///   cookie names: "any account plugin may capture named cookies").
///
/// **Modes.** No cookie requested: the platform's authentication session
/// ([SignInMode.systemSession]); otherwise the isolated web view.
///
/// **Result** (the only data that ever leaves the sheet):
///
/// - `callbackUrl`: the callback navigation's URL as the presenter saw it,
///   query and fragment included, only if [SignInCallbackAddress.accepts]
///   it for this plugin (so at most [signInMaxCallbackUrlChars]
///   characters). Anything else is a refused presenter result and the
///   call ends as cancelled.
/// - `cookies`: a list of `{ name, value, domain }` (domain: the sign-in
///   host it was read for), only for requested names on declared hosts,
///   with a value of at most [cookieMaxNameValueBytes] UTF-8 bytes of
///   cookie-value characters, one per name and host, at most
///   [signInMaxCapturedCookies]; always empty in the system session.
///   `HttpOnly` and `Secure` cookies are included (reading them is why the
///   host captures cookies; the plugin asked for them by name and the user
///   was told at consent). `__Host-` and `__Secure-` names are names like
///   any other. The cookies are also stored in the plugin's own cookie jar
///   when one is given, so `host.fetch` sends them.
///
/// **Errors** besides the argument ones: the user closed the sheet, or the
/// call was cancelled meanwhile (cancelled, timed out, reached
/// [pluginUserWaitCap]): `auth-required` reason `cancelled`. No sheet could
/// be shown: `auth-required` reason `sign-in-unavailable`. Another sheet is
/// open (one at a time in the whole app; a second request is refused, not
/// queued, so a plugin cannot stack sheets): `rate-limited` reason
/// `sign-in-busy` with a retry hint of [pluginQueueRetryAfterSeconds].
/// None of these is a plugin fault.
///
/// **Not while a credit is spent** (owner decision of 2026-12-28). Every
/// request made during `acquire` is `auth-required` reason
/// [signInDuringAcquireReason], before anything else is looked at: the
/// listener confirmed the spend for the account that was signed in, and a
/// sheet could put another one in its place. The host calls `acquire` only
/// for a confirmed spend, so the rule has no exception. A plugin that lets
/// the error pass ends the purchase; the book page then offers the sign-in,
/// which runs `signIn`, and asks for a new confirmation.
///
/// **Unverified plugins** (task 4.21; plugin-host-api spec, "Unverified
/// account plugins warn at every sign-in"). Before every sheet of a plugin
/// whose install record is not [TrustLevel.firstParty], the presenter shows
/// the host-owned warning ([SignInPresenter.warnUnverified]); the sheet
/// opens only after "Continue to sign in". The decision is the host's,
/// from [SignInService.trust] (the install record), and fails safe: no
/// record, an unreadable one or a lookup that throws counts as unverified.
/// Nothing the plugin passes changes it, there is no "do not show again",
/// and the plugin cannot tell whether a warning was shown: Cancel ends the
/// call as `auth-required` reason `cancelled`, exactly like closing the
/// sheet, and a warning that cannot be shown like a sheet that cannot.
///
/// **Time.** The warning and the sheet run inside
/// [HostRequest.whileUserWaits], so the call's deadline is paused from the
/// moment the warning (or the sheet) opens until the sheet closes, capped
/// by [pluginUserWaitCap]; when the request's cancellation fires the
/// presenter is told to close the warning or the sheet.
///
/// **Secrets.** Every captured cookie value, the callback URL, its query
/// and fragment and each of their parameter values are registered with the
/// [SecretRegistry] before the result reaches the plugin. Nothing here logs
/// a URL's query, a cookie value or anything of the page.
library;

import 'dart:async';
import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';

import '../install/install_source.dart';
import '../install/installed_plugins.dart';
import '../install/publisher_keys.dart';
import '../logging/request_log.dart';
import '../logging/secret_registry.dart';
import '../policy.dart';
import '../runtime/host_bridge.dart';
import 'host_service_router.dart';
import 'plugin_cookie_jar.dart';
import 'sign_in_callback.dart';
import 'sign_in_presenter.dart';

/// The installed manifest of [pluginId], or null when none is installed.
typedef SignInManifestLookup = PluginManifest? Function(String pluginId);

/// The trust level recorded when [pluginId] was installed, or null when it
/// is not known. Anything but [TrustLevel.firstParty] (null and a throw
/// included) gets the unverified-plugin warning.
typedef SignInTrustLookup = FutureOr<TrustLevel?> Function(String pluginId);

/// A [SignInTrustLookup] over the install records: the `trust` of
/// [pluginId]'s row, or null when there is none or it cannot be read.
SignInTrustLookup installedTrustLookup(InstalledPluginStore store) =>
    (pluginId) async {
      try {
        return (await store.byId(pluginId))?.trust;
      } on Object {
        return null;
      }
    };

/// The `auth-required` reason of an `openSignIn` made during `acquire`.
const signInDuringAcquireReason = 'sign-in-during-acquire';

/// RFC 6265 cookie-name token (RFC 7230 `tchar`).
final _token = RegExp(r"^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$");

/// RFC 6265 cookie-value characters (no quotes accepted around it here).
final _cookieValue = RegExp(r'^[\x21\x23-\x2B\x2D-\x3A\x3C-\x5B\x5D-\x7E]*$');

/// The `auth.openSignIn` handler of one app.
final class SignInService {
  SignInService({
    required this.presenter,
    required this.manifests,
    required this.trust,
    required this.flavour,
    this.secrets,
    this.cookieStore,
    this.onCompleted,
    this.requests,
  });

  /// Shows the warnings and the sheets.
  final SignInPresenter presenter;

  /// The installed manifests (name, capabilities, sign-in domains).
  final SignInManifestLookup manifests;

  /// The installed plugins' trust levels, which decide whether the
  /// unverified-plugin warning is shown ([installedTrustLookup] in the
  /// app).
  final SignInTrustLookup trust;

  /// The build's flavour, which picks the callback scheme.
  final SignInFlavour flavour;

  /// Where captured values are registered for log redaction.
  final SecretRegistry? secrets;

  /// The plugins' cookie jars; captured cookies are stored in the
  /// plugin's jar too when given.
  final PluginCookieStore? cookieStore;

  /// Called when the user finished a sheet, before the plugin learns of it:
  /// a plugin may ask for a sign-in outside its `signIn`.
  final void Function(String pluginId)? onCompleted;

  /// Where the entry of each sheet goes. The page's own requests are the
  /// system's: Golpo does not see them.
  final PluginRequestLog? requests;

  bool _open = false;

  /// Whether a sign-in sheet is open now.
  bool get isOpen => _open;

  /// The handler of `auth.openSignIn`, for a [HostServiceRouter].
  Map<String, HostMemberHandler> get hostMembers => {
    'auth.openSignIn': openSignIn,
  };

  /// The callback address of [pluginId] in this build.
  SignInCallbackAddress callbackFor(String pluginId) =>
      SignInCallbackAddress(pluginId, flavour: flavour);

  /// Performs `host.auth.openSignIn` for [request]; see the library
  /// comment.
  Future<Object?> openSignIn(HostRequest request) async {
    final options = request.args.isEmpty ? null : request.args.first;
    final url = options is Map<String, Object?> ? options['url'] : null;
    final trace = requests?.begin(
      pluginId: request.pluginId,
      purpose: RequestPurpose.signIn,
      url: url is String ? url : '',
      callId: request.callId,
      entryPoint: request.entryPoint,
    );
    try {
      final result = await _openSignIn(request);
      trace?.handedToSystem(
        'The sign-in page was shown and the user finished it; Golpo does not '
        'see what the page itself requested',
      );
      return result;
    } on HostCallError catch (e) {
      switch (e.reason) {
        case 'cancelled':
          trace?.handedToSystem(
            'The sign-in was closed before it was finished',
            cause: e.reason,
            stage: RequestStage.cancelled,
          );
        case 'sign-in-domain-not-allowed':
          trace?.refused(e.reason!, _whyNotAllowed(url));
        default:
          trace?.refused(e.reason ?? e.code, e.message);
      }
      rethrow;
    }
  }

  Future<Object?> _openSignIn(HostRequest request) async {
    // The entry point is the host's own record of the running call.
    if (request.entryPoint == 'acquire') {
      throw const HostCallError(
        'auth-required',
        'sign-in is not possible while a credit is spent; let acquire fail '
            'with auth-required, and the app offers the sign-in',
        reason: signInDuringAcquireReason,
      );
    }
    final (:url, :cookieNames) = _arguments(request.args);
    final manifest = manifests(request.pluginId);
    if (manifest == null ||
        manifest.id != request.pluginId ||
        !manifest.capabilities.contains(PluginCapability.account)) {
      // host.auth is granted only to account plugins; reaching here without
      // one means the plugin is gone (removed meanwhile).
      throw const HostCallError(
        'plugin-fault',
        'the host member is not available',
        reason: 'unknown-member',
      );
    }
    final SignInDomains domains;
    try {
      domains = SignInDomains.fromManifest(manifest);
    } on ArgumentError {
      throw _notAllowed;
    }
    final start = domains.allowsUrl(url)
        ? domains.checkedUri(Uri.parse(url))
        : null;
    if (start == null) throw _notAllowed;
    if (request.cancellation.isCancelled) throw _cancelled;
    if (_open) {
      throw const HostCallError(
        'rate-limited',
        'another sign-in is open; try again when it is closed',
        reason: 'sign-in-busy',
        retryAfterSeconds: pluginQueueRetryAfterSeconds,
      );
    }
    final callback = callbackFor(request.pluginId);
    final sheet = SignInSheetRequest(
      pluginId: request.pluginId,
      pluginName: _displayName(manifest),
      startUrl: start,
      callback: callback,
      domains: domains,
      cookieNames: cookieNames,
    );

    _open = true;
    var handedOver = false;
    final SignInSheetResult result;
    try {
      // The trust lookup is the host's own work (a database read), not
      // user time: the deadline keeps running while it is made.
      final warn = await Future.any<bool>([
        _needsWarning(request.pluginId),
        request.cancellation.whenCancelled.then((_) => true),
      ]);
      if (request.cancellation.isCancelled) throw _cancelled;
      // The warning and the sheet count as open until the presenter says
      // they closed, even if the request ends first: one at a time.
      final shown = _show(sheet, request, warn: warn);
      handedOver = true;
      unawaited(shown.whenComplete(() => _open = false));
      result = await request.whileUserWaits(
        () => Future.any<SignInSheetResult>([
          shown,
          request.cancellation.whenCancelled.then(
            (_) => const SignInSheetCancelled(),
          ),
        ]),
      );
    } finally {
      if (!handedOver) _open = false;
    }
    if (request.cancellation.isCancelled) throw _cancelled;
    if (result is SignInSheetCompleted) onCompleted?.call(request.pluginId);
    return switch (result) {
      SignInSheetCompleted() => await _completed(sheet, result),
      SignInSheetCancelled() => throw _cancelled,
      SignInSheetUnavailable() => throw const HostCallError(
        'auth-required',
        'the sign-in sheet could not be shown',
        reason: 'sign-in-unavailable',
      ),
    };
  }

  /// Whether [pluginId] gets the unverified-plugin warning: unless its
  /// install record says first-party. Fails safe (unknown, unreadable or a
  /// throwing lookup: warn).
  Future<bool> _needsWarning(String pluginId) async {
    try {
      return await trust(pluginId) != TrustLevel.firstParty;
    } on Object {
      return true;
    }
  }

  /// The warning when [warn], then the sheet. A presenter that throws is a
  /// sheet that could not be shown; a warning answered after the request
  /// ended opens nothing.
  Future<SignInSheetResult> _show(
    SignInSheetRequest sheet,
    HostRequest request, {
    required bool warn,
  }) async {
    final close = request.cancellation.whenCancelled;
    try {
      if (warn) {
        final choice = await presenter.warnUnverified(sheet, close: close);
        if (request.cancellation.isCancelled) {
          return const SignInSheetCancelled();
        }
        switch (choice) {
          case SignInWarningChoice.continueToSignIn:
            break;
          case SignInWarningChoice.cancel:
            return const SignInSheetCancelled();
          case SignInWarningChoice.unavailable:
            return const SignInSheetUnavailable('no warning could be shown');
        }
      }
      return await presenter.present(sheet, close: close);
    } on Object {
      return const SignInSheetUnavailable('the presenter failed');
    }
  }

  Future<Map<String, Object?>> _completed(
    SignInSheetRequest sheet,
    SignInSheetCompleted result,
  ) async {
    final callbackUrl = result.callbackUrl;
    if (!sheet.callback.accepts(callbackUrl)) {
      // A presenter must never complete on anything else; treat it as the
      // sheet closing without a result.
      throw _cancelled;
    }
    final pluginId = sheet.pluginId;
    final registry = secrets;
    if (registry != null) {
      registry.add(pluginId, callbackUrl);
      final q = callbackUrl.indexOf('?');
      final h = callbackUrl.indexOf('#');
      if (q >= 0) registry.add(pluginId, callbackUrl.substring(q + 1));
      if (h >= 0) registry.add(pluginId, callbackUrl.substring(h + 1));
      for (final v in SignInCallbackAddress.parameterValues(callbackUrl)) {
        registry.add(pluginId, v);
      }
    }
    final cookies = sheet.mode == SignInMode.systemSession
        ? const <SignInCapturedCookie>[]
        : filterCapturedCookies(sheet, result.cookies);
    for (final c in cookies) {
      registry?.add(pluginId, c.value);
    }
    final store = cookieStore;
    if (store != null && cookies.isNotEmpty) {
      final jar = store.jarFor(pluginId);
      for (final host in {for (final c in cookies) c.host}) {
        try {
          await jar.setFromSignIn(Uri.https(host, '/'), [
            for (final c in cookies)
              if (c.host == host)
                CapturedCookie(
                  name: c.name,
                  value: c.value,
                  secure: c.secure,
                  httpOnly: c.httpOnly,
                  path: c.path,
                ),
          ]);
        } on Exception {
          // The plugin still gets the values; the jar copy is a convenience.
        }
      }
    }
    return {
      'callbackUrl': callbackUrl,
      'cookies': [
        for (final c in cookies)
          {'name': c.name, 'value': c.value, 'domain': c.host},
      ],
    };
  }
}

/// The cookies of [captured] the plugin may receive for [sheet]: requested
/// names only, on its declared sign-in domains only, with a valid value of
/// at most [cookieMaxNameValueBytes] bytes; the first per (host, name); at
/// most [signInMaxCapturedCookies]. Hosts are reported canonically.
List<SignInCapturedCookie> filterCapturedCookies(
  SignInSheetRequest sheet,
  Iterable<SignInCapturedCookie> captured,
) {
  final names = sheet.cookieNames.toSet();
  final seen = <String>{};
  final out = <SignInCapturedCookie>[];
  for (final c in captured) {
    if (out.length >= signInMaxCapturedCookies) break;
    if (!names.contains(c.name)) continue;
    final host = normalizeHostName(c.host);
    if (host == null || !sheet.domains.allowsHost(host)) continue;
    if (!_cookieValue.hasMatch(c.value) ||
        utf8.encode(c.name).length + utf8.encode(c.value).length >
            cookieMaxNameValueBytes) {
      continue;
    }
    if (!seen.add('$host\u0000${c.name}')) continue;
    out.add(
      SignInCapturedCookie(
        host: host,
        name: c.name,
        value: c.value,
        domain: c.domain,
        path: c.path,
        secure: c.secure,
        httpOnly: c.httpOnly,
      ),
    );
  }
  return out;
}

/// [manifest]'s name as the consent screen shows it (bounded, without
/// invisible or direction-changing characters); its id when nothing
/// visible is left.
String _displayName(PluginManifest manifest) {
  final name = boundedDisplayText(
    manifest.name,
    ManifestLimits.nameMaxLength,
  ).trim();
  return name.isEmpty ? manifest.id : name;
}

/// The rule that refused [url], for the plugin's log.
String _whyNotAllowed(Object? url) {
  final (cause, why) = explainRefusedAddress('$url', null);
  if (cause != RequestCause.hostNotInManifest) return why;
  return '${normalizeHostName(Uri.parse('$url').host)} is missing from '
      'permissions.signIn';
}

const _notAllowed = HostCallError(
  'plugin-fault',
  'the sign-in URL must be https on one of the declared sign-in domains',
  reason: 'sign-in-domain-not-allowed',
);

const _cancelled = HostCallError(
  'auth-required',
  'sign-in was cancelled',
  reason: 'cancelled',
);

HostCallError _invalid(String message) =>
    HostCallError('plugin-fault', message, reason: 'invalid-argument');

({String url, List<String> cookieNames}) _arguments(List<Object?> args) {
  if (args.length != 1) {
    throw _invalid('openSignIn takes one argument, { url, captureCookies }');
  }
  final options = args[0];
  if (options is! Map<String, Object?>) {
    throw _invalid('openSignIn takes an object { url, captureCookies }');
  }
  for (final key in options.keys) {
    if (key != 'url' && key != 'captureCookies') {
      throw _invalid(
        'openSignIn takes only the options url and captureCookies',
      );
    }
  }
  final url = options['url'];
  if (url is! String || url.isEmpty) {
    throw _invalid('url must be a non-empty string');
  }
  if (url.length > signInMaxUrlChars) {
    throw _invalid('url is longer than $signInMaxUrlChars characters');
  }
  final raw = options['captureCookies'];
  final names = <String>[];
  if (raw != null) {
    if (raw is! List<Object?>) {
      throw _invalid('captureCookies must be a list of cookie names');
    }
    if (raw.length > signInMaxCookieNames) {
      throw _invalid('captureCookies lists more than $signInMaxCookieNames');
    }
    for (final name in raw) {
      if (name is! String ||
          name.length > signInMaxCookieNameChars ||
          !_token.hasMatch(name)) {
        throw _invalid('captureCookies must list valid cookie names');
      }
      if (names.contains(name)) {
        throw _invalid('captureCookies lists a name twice');
      }
      names.add(name);
    }
  }
  return (url: url, cookieNames: names);
}
