/// What the host does with each gateway failure and what it tells the user
/// (task 4.9 of add-plugin-runtime; plugin-host-api spec, "Error taxonomy":
/// "Each code SHALL map to a distinct host behaviour and user message").
///
/// One table, [describeGatewayError]. The message is plain text: the host's
/// own sentence, then (when the plugin gave one) the plugin's text quoted and
/// attributed to the plugin by name. Plugin-supplied text (the message and
/// the plugin's name) is redacted again with the caller's redaction, stripped
/// of control characters, cut (200 characters for the message,
/// `maxAttributedNameChars` for the name) and never interpreted: a `<b>` or a
/// URL in it stays literal characters for the UI to draw as text.
library;

import '../policy.dart';
import '../services/plugin_errors.dart';
import 'gateway_result.dart';

/// What the host does after a failure.
enum GatewayErrorBehaviour {
  /// Nothing to do: the failure is final for this request.
  none,

  /// The same call may be tried again now (a transient failure).
  retry,

  /// The entry point is shut; call again after
  /// [GatewayErrorDescription.retryAfter].
  backOff,

  /// The account needs signing in; offer the sign-in action.
  signIn,

  /// The app must ask the user again (a spend confirmation was refused).
  askAgain,
}

/// The host's answer to a [GatewayError].
final class GatewayErrorDescription {
  const GatewayErrorDescription({
    required this.behaviour,
    required this.userMessage,
    this.pluginMessage,
    this.action,
    this.retryAfter,
  });

  final GatewayErrorBehaviour behaviour;

  /// Plain text for the user, attributed: `<plugin name>: <sentence>` and,
  /// when the plugin gave text, ` <plugin name> said: "<text>"`.
  final String userMessage;

  /// The cleaned plugin text inside [userMessage], or null.
  final String? pluginMessage;

  /// The label of the action to offer ("Sign in"), or null.
  final String? action;

  /// For [GatewayErrorBehaviour.backOff]: how long to wait.
  final Duration? retryAfter;
}

/// Maps [error] to behaviour and user message for the plugin called
/// [pluginName]. [redact] is applied to every piece of plugin text before it
/// is cut (pass the plugin's `SecretRedactor.redactText`); without it only
/// the redaction the gateway already did applies.
GatewayErrorDescription describeGatewayError(
  GatewayError error, {
  required String pluginName,
  String Function(String text)? redact,
}) {
  String clean(String text, int max) => redactBounded(
    text,
    redact ?? (t) => t,
    (t) => _squash(plainPluginText(t, max: max)),
  );
  final name = clean(
    pluginName.trim().isEmpty ? 'This plugin' : pluginName,
    maxAttributedNameChars,
  );
  final raw = error.message;
  final detail = raw == null || raw.trim().isEmpty
      ? null
      : clean(raw, maxPluginErrorMessageChars);

  final row = _rowOf(error);
  final sentence = row.sentence;
  final said = detail == null ? '' : ' $name said: "$detail"';
  return GatewayErrorDescription(
    behaviour: row.behaviour,
    userMessage: '$name: $sentence$said',
    pluginMessage: detail,
    action: row.action,
    retryAfter: row.retryAfter,
  );
}

typedef _Row = ({
  GatewayErrorBehaviour behaviour,
  String sentence,
  String? action,
  Duration? retryAfter,
});

_Row _row(
  GatewayErrorBehaviour behaviour,
  String sentence, {
  String? action,
  Duration? retryAfter,
}) => (
  behaviour: behaviour,
  sentence: sentence,
  action: action,
  retryAfter: retryAfter,
);

/// The table. A `switch` without a default: a new [GatewayErrorCode] fails to
/// compile until it has a row.
_Row _rowOf(GatewayError e) {
  switch (e.code) {
    case GatewayErrorCode.authRequired:
      return _row(
        GatewayErrorBehaviour.signIn,
        e.reason == 'cancelled'
            ? 'Sign-in was cancelled'
            : 'Sign in to continue',
        action: 'Sign in',
      );
    case GatewayErrorCode.notEntitled:
      return _row(
        GatewayErrorBehaviour.none,
        e.reason == 'not-found'
            // A text format the plugin does not have is `not-found` too
            // (spec, "Format not offered"): the title itself is fine.
            ? (e.entryPoint == 'getTextDownload'
                  ? 'This format is not available'
                  : 'This title is no longer available')
            : "You don't have this title",
      );
    case GatewayErrorCode.rateLimited:
      final seconds = e.retryAfterSeconds;
      final wait = seconds == null
          ? gatewayDefaultBackoff
          : Duration(seconds: seconds);
      return _row(
        GatewayErrorBehaviour.backOff,
        'Try again in ${_waitText(wait.inSeconds)}',
        retryAfter: wait,
      );
    case GatewayErrorCode.network:
      return _row(
        GatewayErrorBehaviour.retry,
        e.reason == 'offline'
            ? 'No internet connection'
            : "Couldn't reach the service",
      );
    case GatewayErrorCode.pluginFault:
      return _row(
        GatewayErrorBehaviour.none,
        e.pluginSuspended
            ? 'Something went wrong and the plugin was paused'
            : 'Something went wrong',
      );
    case GatewayErrorCode.unsupported:
      return _row(GatewayErrorBehaviour.none, "This plugin can't do that");
    case GatewayErrorCode.disabled:
      return _row(GatewayErrorBehaviour.none, 'The plugin is turned off');
    case GatewayErrorCode.suspended:
      return _row(GatewayErrorBehaviour.none, 'The plugin is paused');
    case GatewayErrorCode.notInstalled:
      return _row(GatewayErrorBehaviour.none, 'The plugin is not installed');
    case GatewayErrorCode.cancelled:
      return _row(GatewayErrorBehaviour.none, 'Cancelled');
    case GatewayErrorCode.invalidArgument:
      return _row(GatewayErrorBehaviour.none, 'That request was not valid');
    case GatewayErrorCode.damaged:
      return _row(
        GatewayErrorBehaviour.none,
        'The plugin is damaged. Reinstall it',
      );
    case GatewayErrorCode.unavailable:
      return _row(GatewayErrorBehaviour.retry, 'The plugin was busy updating');
    case GatewayErrorCode.confirmationRefused:
      return _row(GatewayErrorBehaviour.askAgain, 'Please confirm again');
  }
}

/// "a second", "30 seconds", "a minute", "3 minutes", "an hour": rounded up
/// to the next whole unit, and exactly "a minute" for 60 seconds.
String _waitText(int seconds) {
  if (seconds <= 1) return 'a second';
  if (seconds < 60) return '$seconds seconds';
  final minutes = (seconds / 60).ceil();
  if (minutes == 1) return 'a minute';
  if (minutes < 60) return '$minutes minutes';
  final hours = (minutes / 60).ceil();
  return hours == 1 ? 'an hour' : '$hours hours';
}

String _squash(String s) => s.replaceAll(RegExp(r' {2,}'), ' ').trim();
