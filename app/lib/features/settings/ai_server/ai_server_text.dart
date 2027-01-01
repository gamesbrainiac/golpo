/// Every word of the settings of the user's AI server and of the question
/// before text is sent (add-book-summaries design D2, D4, D7 and D17).
library;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show SecureStoreException;

const aiServerTitle = 'AI summaries';
const aiServerIntro =
    'Golpo can write summaries of what you have heard with an AI of your own: '
    'Ollama or LM Studio on your computer, or any other server with an '
    'OpenAI-compatible address. Nothing is sent until you set it up.';

/// With a change that would lose the token and the consent (D22).
const aiServerKeepBoth = 'To keep both, add another source instead.';

/// For the overview, in place of a name that would show the address.
const aiServerOwnServer = 'Your own server';

const aiServerAddressLabel = 'Address';
const aiServerAddressHint = 'http://192.168.1.20:11434/v1';
const aiServerUnsaved = 'Not saved yet. "Test connection" saves it.';
const aiServerUnsavedDropsToken =
    'Not saved yet. "Test connection" saves it, and removes the saved token '
    'and your consent, because they belong to the address before. '
    '$aiServerKeepBoth';

/// The same for every address, at home or on the internet (D25).
const aiServerWhoReads =
    'Whoever runs the AI there can read what it gets. On a computer of your '
    'own, that is you. A paid service may charge you for it.';

/// Under the field for the address.
const aiServerAddressNote =
    'Golpo sends the text, and the token if you enter one, to this address. '
    '$aiServerWhoReads';

/// The warning beside an `http` address (D17).
const aiServerPlainHttpWarning =
    'Not encrypted: others on the same network can read the text and the '
    'token. Use an http address only at home. On another network, a '
    'different device can have the same address and would receive them. An '
    'https address is safer.';

const aiServerTokenLabel = 'Token (optional)';
const aiServerTokenHeading = 'Token';
const aiServerTokenSaved = 'Saved. It is not shown again.';
const aiServerTokenReplace = 'Replace token';
const aiServerTokenRemove = 'Remove token';
const aiServerTokenKeep = 'Keep the saved token';

const aiServerTest = 'Test connection';
const aiServerStop = 'Stop';
const aiServerTesting = 'Connecting to the server';

String aiServerConnected(int models) => models == 1
    ? 'Connected. The server has 1 model.'
    : 'Connected. The server has $models models.';

const aiServerNoModels =
    'Connected, but the server has no models. Add a model on the server and '
    'test again, or type its name under Model.';

const aiServerModelLabel = 'Model';
const aiServerModelNone = 'Not chosen';
const aiServerModelFieldLabel = 'Name of the model';
const aiServerModelChoose = 'Choose a model';
const aiServerModelType = 'Or type the name as the server writes it.';
const aiServerModelTypeOnly =
    'Type the name as the server writes it. After "Test connection" you can '
    'choose from the list of the server, if it has one.';
const aiServerModelUse = 'Use this name';
const aiServerModelInvalid =
    'Enter the name of a model, at most 200 characters.';

const aiServerContextLabel = 'Text the model reads at once';
const aiServerContextExplanation =
    'Longer chapters are summarised in parts of this size. Choose a larger '
    'one only when your server is set to it as well: a server set to less '
    'cuts the text off without saying so, and the summary misses the rest. '
    'In Ollama the setting is OLLAMA_CONTEXT_LENGTH, in LM Studio it is the '
    'context length of the model.';

/// "4,096 tokens".
String aiServerContextSize(int tokens) => '${_grouped(tokens)} tokens';

/// Three words for four tokens, as English text roughly has.
String aiServerContextWords(int tokens) =>
    'About ${_grouped(tokens * 3 ~/ 4 ~/ 1000 * 1000)} words';

String _grouped(int n) => '$n'.replaceAllMapped(
  RegExp(r'\d(?=(?:\d{3})+$)'),
  (digit) => '${digit[0]},',
);

const aiServerConsentHeading = 'Sending text';
const aiServerConsentMissing =
    'Golpo asks before it sends text to this server for the first time.';
String aiServerConsentGiven(AiServerAddress address) =>
    'You agreed that Golpo sends text of your books to '
    '${address.origin}.';

const aiServerConsentStuck =
    'You withdrew your consent, and Golpo sends no text to this server. The '
    'consent could not be deleted from this device yet. Unlock the device and '
    'withdraw it again.';
const aiServerConsentShow = 'See what is sent';
const aiServerConsentWithdraw = 'Withdraw consent';

// The question itself.
const aiConsentTitle = 'Send text to this address?';
const aiConsentSent =
    'To write summaries and to find the people and places, Golpo sends parts '
    'of the text of your books. A chapter is sent once for its summary and '
    'once more for its names. Golpo also sends the names it found with a line '
    'about each, the name you ask about, and the instruction what to do with '
    'them. All of this goes to';
const aiConsentWhoReads =
    'The token goes there too, if you have saved one. $aiServerWhoReads';
const aiConsentNotSent =
    'Only text up to where you have listened. Not the title, the author, '
    'file names, your library or your position.';
const aiConsentScope =
    'This holds for every book with a text, until you change the server or '
    'withdraw it in Settings, $aiServerTitle.';

/// With several sources (D22).
String aiConsentSource(String name) => 'Saved as "$name"';
const aiConsentScopeSeveral =
    'It is for this source only. Golpo asks again for every other one.';
const aiConsentYes = 'Agree';
const aiConsentNo = 'Not now';

// The question of the system about the home network, explained beforehand.
const aiLocalNetworkTitle = 'Let Golpo reach your home network?';
String aiLocalNetworkWhy(TargetPlatform platform, {required bool isSure}) =>
    'This server ${isSure ? 'is' : 'may be'} in your home network. ${_system(platform)} may now ask '
    'whether Golpo may connect to devices there. It calls this '
    '"${_permission(platform)}".';
const aiLocalNetworkLimits =
    'For your summaries, Golpo connects only to the address you entered and '
    'searches for no other device. If you do not allow it, Golpo cannot reach '
    'this server.';
const aiLocalNetworkGo = 'Continue';
const aiLocalNetworkNotNow = 'Not now';
const aiLocalNetworkSkipped =
    'Not connected. Test the connection again when Golpo may reach your home '
    'network.';
const aiLocalNetworkOpenSettings = 'Open settings';

/// Added to a failure where the system may have refused without saying so.
String aiLocalNetworkMaybe(TargetPlatform platform) =>
    '${_system(platform)} may also be keeping Golpo from your home network, '
    'which Golpo cannot always tell. Look in the system settings of Golpo '
    'whether "${_permission(platform)}" is allowed.';

String _system(TargetPlatform platform) =>
    platform == TargetPlatform.iOS ? 'iOS' : 'Android';

String _permission(TargetPlatform platform) =>
    platform == TargetPlatform.iOS ? 'Local Network' : 'Nearby devices';

// Summaries ahead of time (D11).
const aiAheadHeading = 'Ahead of time';
const aiAheadTitle = 'Prepare while charging';
const aiAheadExplanation =
    'Golpo sends the chapters you have finished to this server and keeps their '
    'summaries and the people and places in them, so that a recap is ready '
    'sooner. Only while this device charges on a network without a data limit, '
    'and only for books you have begun and not finished.';

/// What to expect of it: nothing runs once the app is closed.
String aiAheadLimits(TargetPlatform platform) => platform == TargetPlatform.iOS
    ? '"$aiServerTest" has to have succeeded once before. This works while '
          'Golpo is open on the screen or playing. iOS stops it soon after you '
          'leave Golpo, and it goes on the next time.'
    : 'This works while Golpo is open or playing. Android may stop it some time '
          'after you leave Golpo, and it goes on the next time.';

const aiAheadOnlyInUse =
    'This source is not in use, so nothing is prepared with it now.';

/// Instead of the switch's effect with an `http` address (`mayPrepareAhead`).
const aiAheadNeedsHttps =
    'This needs an https address. On another network, a different device can '
    'have the same http address, and would receive your token and the text '
    'while nobody looks on. You can still ask for each summary yourself.';

const aiServerRemove = 'Remove server';
const aiServerRemoveTitle = 'Remove the server?';
const aiServerRemoveBody =
    'This removes the address, the token, the model and your consent from '
    'this device. A summary that is being made is stopped.';
const aiServerRemoveYes = 'Remove';
const aiServerCancel = 'Cancel';

const aiServerRemoved = 'The server is removed.';

// Several sources, one in use (D22).
const aiSourcesIntro =
    'All books use the source you choose here. Each source keeps its own token, '
    'model and consent. Summaries you already have stay when you choose '
    'another one.';
const aiSourcesNoneInUse =
    'No source is in use, so Golpo makes no summaries. Choose one.';
const aiSourceInUse = 'In use for all books';
const aiSourceNotInUse = 'Not in use for your books.';
const aiSourceUse = 'Use for all books';
const aiSourceNoModel = 'No model chosen yet';
const aiSourceAdd = 'Add a source';
const aiSourceAddAnother = 'Add another source';
const aiSourceAddWhy =
    'For example a second computer, or another model on the same one. You then '
    'choose which one your books use.';
String aiSourceOpen(String name) => 'Settings of $name';
const aiSourceNameLabel = 'Name';
const aiSourceNameTitle = 'Name of this source';
const aiSourceNameHint = 'Leave it empty for a name made by Golpo.';
const aiSourceNameSave = 'Save name';
const aiSourceNameInvalid = 'Enter at most 60 characters in one line.';
const aiSourceNameTaken = 'Another source has this name already.';
const aiSourceUnnamed = 'AI source';
const aiSourceRemovalUnfinished =
    'You removed this source, and Golpo does not use it any more. Something '
    'of it could not be deleted from this device yet. Unlock the device and '
    'remove it again.';
const aiSourceRemoveAgain = 'Remove again';
const aiSourceGone = 'This source is not there any more.';
const aiSourceRemove = 'Remove this source';
const aiSourceRemoveTitle = 'Remove this source?';
const aiSourceRemoveBody =
    'This removes its address, token, model and your consent from this device. '
    'A summary that it is making is stopped. Summaries you already have stay.';
const aiSourceRemoveInUse =
    'Your books use this source. Afterwards none is in use until you choose '
    'another one.';
String aiSourceRemoved(String name) => '$name is removed.';
const aiServerTokenRemoved = 'The token is removed.';
const aiServerConsentWithdrawn =
    'Consent withdrawn. Golpo sends no text to this server.';

const aiServerStorageFailed =
    "Golpo could not use this device's secure storage. Unlock the device and "
    'try again.';
const aiServerTryAgain = 'Try again';

/// What to tell the user about [error], and what to do about it. Fixed text:
/// nothing the server, the system or the user wrote is in it.
String aiServerErrorText(Object error) => switch (error) {
  AiServerException(:final failure, :final statusCode) => aiServerFailureText(
    failure,
    statusCode: statusCode,
  ),
  SecureStoreException() => aiServerStorageFailed,
  _ => 'Something went wrong. Try again.',
};

String aiServerFailureText(
  AiServerFailure failure, {
  int? statusCode,
}) => switch (failure) {
  AiServerFailure.invalidAddress =>
    'This is not a valid address. Enter one like $aiServerAddressHint, with '
        'http or https in front.',
  AiServerFailure.invalidToken =>
    'The token contains characters that a token cannot have, such as a space '
        'or a line break. Copy it again.',
  AiServerFailure.needsHttps =>
    'This address needs HTTPS. An http address works only for a computer in '
        'your home network. Enter an address that begins with https.',
  AiServerFailure.notFound =>
    'No server with this name was found. Check the spelling, or enter the '
        'number address of the computer, such as 192.168.1.20.',
  AiServerFailure.cannotConnect =>
    'The server could not be reached. Check that it is running, that this '
        'device is in the same network, and that the server accepts other '
        'devices: Ollama does so only when OLLAMA_HOST is set to 0.0.0.0.',
  AiServerFailure.localNetworkRefused =>
    'Golpo is not allowed to connect to devices in your home network, so it '
        'could not reach the server. Allow '
        '"${_permission(defaultTargetPlatform)}" in the system settings of '
        'Golpo, then try again.',
  AiServerFailure.certificate =>
    'The secure connection failed, because this device does not trust the '
        'certificate of the server. Check that the certificate is valid and '
        'made for this address.',
  AiServerFailure.timeout =>
    'The server took too long to answer. Check that it is not busy with '
        'something else, and try again.',
  AiServerFailure.tokenRefused =>
    'The server did not accept the token. Enter the token of this server, or '
        'make a new one there.',
  AiServerFailure.limited =>
    'The server says there were too many requests, or that no credit is '
        'left. Wait a little and try again. If you pay for this AI, check '
        'your credit there.',
  AiServerFailure.redirected =>
    'The server points to another address, and Golpo does not follow it. '
        'Enter that address here instead.',
  AiServerFailure.refused when statusCode == 404 =>
    'The server answered, but not at this path. For Ollama and LM Studio the '
        'address ends in /v1. If your server has no list of models, type the '
        'name under Model.',
  AiServerFailure.refused =>
    'The server refused the request. Look at the messages of the server, and '
        'try again. If it has no list of models, type the name under Model.',
  AiServerFailure.tooLarge =>
    'The answer of the server is too large. Check that the address is the one '
        'of an AI server.',
  AiServerFailure.invalidAnswer =>
    'The server answered with something Golpo does not understand. Check that '
        'the address ends in /v1, or type the name under Model if your server '
        'has no list of models.',
  AiServerFailure.answerCutOff =>
    'The server stopped in the middle of its answer. Raise the context size '
        'of the server.',
  AiServerFailure.noConsent =>
    'You have not agreed to send text to this server. Golpo asks again '
        'before the next summary.',
  AiServerFailure.cancelled => 'Stopped.',
};
