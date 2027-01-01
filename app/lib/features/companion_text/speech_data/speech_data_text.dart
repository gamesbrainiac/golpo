// Every word about speech data that is shown or said, in one place
// (follow-the-audio design D2 and D7).
import 'package:golpo/features/companion_text/speech_data/speech_data_catalog.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_state.dart';
import 'package:golpo_core/golpo_core.dart';

/// "35 MB": whole megabytes, and never none.
String speechDataSize(int bytes) {
  final megabytes = (bytes / 1000000).round();
  return '${megabytes < 1 ? 1 : megabytes} MB';
}

String _language(SpeechDataPack pack) =>
    SearchStrings.languageName(pack.language) ?? pack.language;

// The question.

String speechDataQuestionTitle(SpeechDataPack pack) =>
    'Download speech data for ${_language(pack)}?';

const speechDataQuestionWhy =
    'Golpo needs it to follow the audio in the text. It is downloaded once, '
    'and the audiobook stays on this device.';

/// The size and the source, in the box of the question.
String speechDataQuestionWhat(SpeechDataPack pack) =>
    '${speechDataSize(pack.downloadBytes)} from $speechDataSourceName';

const speechDataQuestionPrivacy =
    'Nothing about you or your book is sent. As with every download, '
    '$speechDataSourceName sees the internet address of your connection.';

String speechDataQuestionRoom(SpeechDataPack pack) =>
    'It takes up ${speechDataSize(pack.installedBytes)} on this device. You '
    'can remove it in Settings.';

/// Added while "Download over Wi-Fi only" is on.
const speechDataQuestionWifi = 'Golpo downloads it over Wi-Fi only.';

const speechDataYes = 'Download';
const speechDataNo = 'Not now';

// The state.

String speechDataTitle(SpeechDataPack pack) =>
    'Speech data for ${_language(pack)}';

const speechDataRemove = 'Remove';
const speechDataCancel = 'Cancel';
const speechDataTryAgain = 'Try again';

/// What the button says to a screen reader, where the title is not beside it.
String speechDataButtonLabel(String button, SpeechDataPack pack) =>
    '$button, speech data for ${_language(pack)}';

/// What the progress bar says to a screen reader.
const speechDataProgressLabel = 'Downloading speech data';

String speechDataStateText(SpeechDataState state, SpeechDataPack pack) =>
    switch (state) {
      SpeechDataMissing() || SpeechDataAsking() =>
        'Not on this device. ${speechDataQuestionWhat(pack)}.',
      SpeechDataWaiting(forWifi: true) => 'Waiting for Wi-Fi',
      SpeechDataWaiting() => 'Waiting for a connection',
      SpeechDataLoading(preparing: true) => 'Getting it ready...',
      SpeechDataLoading(:final doneBytes, :final totalBytes) =>
        '${doneBytes ~/ 1000000} of ${speechDataSize(totalBytes)}',
      SpeechDataReady(:final bytes) =>
        'On this device, ${speechDataSize(bytes)}',
      SpeechDataFailed(:final reason) => speechDataFailureText(reason, pack),
    };

String speechDataFailureText(
  SpeechDataFailure reason,
  SpeechDataPack pack,
) => switch (reason) {
  SpeechDataFailure.network =>
    'The download did not work. Check your connection and try again.',
  SpeechDataFailure.unsafe =>
    'Golpo could not make a safe connection. Another network may help.',
  SpeechDataFailure.source =>
    '$speechDataSourceName does not offer the file at the moment. Try again '
        'later.',
  SpeechDataFailure.changed =>
    'The download was not the file Golpo expected, so Golpo deleted it. You '
        'can try again.',
  SpeechDataFailure.damaged =>
    'The speech data on this device was damaged, so Golpo deleted it. You '
        'can download it again.',
  SpeechDataFailure.storageFull =>
    'There is not enough free space on this device. Golpo needs about '
        '${speechDataSize(StoragePolicy.requiredFor(pack.downloadBytes + pack.installedBytes))} '
        'for the download.',
  SpeechDataFailure.device =>
    'Something went wrong with the speech data. Try again.',
  SpeechDataFailure.notDeleted =>
    'Golpo could not delete all of the speech data. Try again.',
};

// A text in another language.

/// Stands in place of the offer. Null when there is speech data.
String? speechLanguageNotice(SpeechLanguage language) => switch (language) {
  SpeechLanguageKnown() => null,
  SpeechLanguageWithoutData(:final name) =>
    'Golpo cannot follow the audio in ${name ?? 'the language of this text'} '
        'yet. It still estimates your place.',
  SpeechLanguageUnknown() =>
    'Golpo does not know the language of this text, so it cannot follow the '
        'audio. It still estimates your place.',
};
