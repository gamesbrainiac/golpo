/// What can go wrong with an AI server, in a form that is safe to show and to
/// log (add-book-summaries design D3 and D4).
library;

/// Why a request to an AI server failed. The [message] is fixed text: it never
/// holds an address, a token, book text or an answer.
enum AiServerFailure {
  /// The typed address is not one Golpo can use.
  invalidAddress(
    'This is not a valid address. It looks like '
    'http://192.168.1.20:11434/v1.',
  ),

  /// The token holds something a token cannot hold, such as a line break.
  invalidToken('The token contains characters that a token cannot have.'),

  /// Plain HTTP to an address outside the home network.
  needsHttps(
    'This address needs HTTPS. Plain HTTP works only on your home network.',
  ),

  /// The name of the server has no address.
  notFound('No server with this name was found.'),

  /// The connection was not made, or it broke.
  cannotConnect('Golpo could not connect to the server.'),

  /// The system of the device keeps Golpo from the home network. The client
  /// cannot know this: the app finds it out after a failed connection.
  localNetworkRefused(
    'Golpo is not allowed to connect to devices in the home network.',
  ),

  /// The secure connection failed, for example over a bad certificate.
  certificate('The secure connection to the server failed.'),

  /// The server took longer than allowed.
  timeout('The server took too long to answer.'),

  /// The server refused the token, or wants one (401 or 403).
  tokenRefused('The server did not accept the token.'),

  /// Too many requests (429) or no credit left (402). The body that says which
  /// is never read, so it cannot quote anything.
  limited(
    'The server says there were too many requests, or that no credit is left.',
  ),

  /// The server sent the request elsewhere, which is never followed.
  redirected('The server points to another address. Enter that one instead.'),

  /// Any other status that is not a success.
  refused('The server refused the request.'),

  /// The answer is larger than allowed.
  tooLarge('The answer of the server is too large.'),

  /// The answer is empty, not JSON or not what the protocol says.
  invalidAnswer('The server sent an answer that Golpo does not understand.'),

  /// The model stopped in the middle of its answer, for lack of room.
  answerCutOff(
    'The server stopped before its answer was complete. Raise the context size '
    'of the server.',
  ),

  /// The user has not agreed to send text to this address.
  noConsent('You have not agreed to send text to this address.'),

  /// The user stopped the request.
  cancelled('The request was stopped.');

  const AiServerFailure(this.message);

  final String message;
}

/// A failed request. It carries no detail of the cause on purpose: the texts
/// of `dart:io` and of the JSON parser quote addresses and content.
final class AiServerException implements Exception {
  const AiServerException(this.failure, {this.statusCode});

  /// For the [status] of an answer that is an error or a redirect.
  factory AiServerException.ofStatus(int status) =>
      AiServerException(switch (status) {
        401 || 403 => AiServerFailure.tokenRefused,
        402 || 429 => AiServerFailure.limited,
        >= 300 && < 400 => AiServerFailure.redirected,
        _ => AiServerFailure.refused,
      }, statusCode: status);

  final AiServerFailure failure;

  /// The HTTP status, when the server answered with one that is an error, or
  /// the one that stands for an error in the middle of a stream.
  final int? statusCode;

  @override
  String toString() =>
      'AiServerException(${failure.name}'
      '${statusCode == null ? '' : ', status $statusCode'})';
}
