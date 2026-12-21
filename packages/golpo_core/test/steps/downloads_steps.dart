/// Step definitions for the `downloads` domain features. Every step throws
/// until the task named by its scenario's `@wip` tag (SRD-303 to SRD-315, SRD-328
/// and SRD-331 for the owner-run ones) implements it. Scenario steps use the
/// fake range server (`tools/fake-range-server`) for transfers.
library;

import 'registry.dart';

Never _pending(String step) => throw UnimplementedError(step);

/// Registers the steps of `features/downloads` tagged `@domain`.
void registerDownloadsSteps(StepRegistry registry) {
  registry
    ..define(
      'Golpo\'s activity shows only the progress ring',
      (ctx, args) => _pending('Golpo\'s activity shows only the progress ring'),
    )
    ..define(
      'Retry calls the import entry point again',
      (ctx, args) => _pending('Retry calls the import entry point again'),
    )
    ..define('Wi-Fi drops', (ctx, args) => _pending('Wi-Fi drops'))
    ..define(
      'a Wi-Fi only download is transferring',
      (ctx, args) => _pending('a Wi-Fi only download is transferring'),
    )
    ..define(
      'a book was handed off from the plugin {string}',
      (ctx, args) => _pending('a book was handed off from the plugin {string}'),
    )
    ..define(
      'a confirmation names {string}',
      (ctx, args) => _pending('a confirmation names {string}'),
    )
    ..define(
      'a descriptor suggests the file name {string}',
      (ctx, args) => _pending('a descriptor suggests the file name {string}'),
    )
    ..define(
      'a descriptor with a content key',
      (ctx, args) => _pending('a descriptor with a content key'),
    )
    ..define(
      'a descriptor with a file of {int} bytes is enqueued',
      (ctx, args) =>
          _pending('a descriptor with a file of {int} bytes is enqueued'),
    )
    ..define(
      'a descriptor with a total of {int} bytes is enqueued',
      (ctx, args) =>
          _pending('a descriptor with a total of {int} bytes is enqueued'),
    )
    ..define(
      'a descriptor with {int} files is enqueued',
      (ctx, args) => _pending('a descriptor with {int} files is enqueued'),
    )
    ..define(
      'a descriptor with {string}, a valid key and IV and the fixture ciphertext',
      (ctx, args) => _pending(
        'a descriptor with {string}, a valid key and IV and the fixture ciphertext',
      ),
    )
    ..define(
      'a descriptor without a content key',
      (ctx, args) => _pending('a descriptor without a content key'),
    )
    ..define(
      'a descriptor without chapters',
      (ctx, args) => _pending('a descriptor without chapters'),
    )
    ..define(
      'a download at {int} percent and no other live activity',
      (ctx, args) =>
          _pending('a download at {int} percent and no other live activity'),
    )
    ..define(
      'a download book source with file {int} of {int} complete',
      (ctx, args) =>
          _pending('a download book source with file {int} of {int} complete'),
    )
    ..define(
      'a download is enqueued',
      (ctx, args) => _pending('a download is enqueued'),
    )
    ..define(
      'a download is running on the device',
      (ctx, args) => _pending('a download is running on the device'),
    )
    ..define(
      'a download is shown in the activity',
      (ctx, args) => _pending('a download is shown in the activity'),
    )
    ..define(
      'a download manager with a fake transfer engine',
      (ctx, args) => _pending('a download manager with a fake transfer engine'),
    )
    ..define(
      'a download of that plugin is enqueued on cellular',
      (ctx, args) =>
          _pending('a download of that plugin is enqueued on cellular'),
    )
    ..define('a download runs', (ctx, args) => _pending('a download runs'))
    ..define(
      'a failed entry whose first {int} files are verified',
      (ctx, args) =>
          _pending('a failed entry whose first {int} files are verified'),
    )
    ..define(
      'a fake import service',
      (ctx, args) => _pending('a fake import service'),
    )
    ..define(
      'a fake import service that rejects the import',
      (ctx, args) => _pending('a fake import service that rejects the import'),
    )
    ..define(
      'a file URL redirects to a domain the plugin did not declare',
      (ctx, args) => _pending(
        'a file URL redirects to a domain the plugin did not declare',
      ),
    )
    ..define(
      'a file is transferring',
      (ctx, args) => _pending('a file is transferring'),
    )
    ..define(
      'a file whose hash differs twice in a row',
      (ctx, args) => _pending('a file whose hash differs twice in a row'),
    )
    ..define(
      'a file with the expected size and hash',
      (ctx, args) => _pending('a file with the expected size and hash'),
    )
    ..define(
      'a half-finished book with part files, temporary files and keys',
      (ctx, args) => _pending(
        'a half-finished book with part files, temporary files and keys',
      ),
    )
    ..define(
      'a part file cannot be deleted',
      (ctx, args) => _pending('a part file cannot be deleted'),
    )
    ..define(
      'a part file has no entry',
      (ctx, args) => _pending('a part file has no entry'),
    )
    ..define(
      'a part file of {int} MB exists',
      (ctx, args) => _pending('a part file of {int} MB exists'),
    )
    ..define(
      'a part file of {int} MB exists with the validator {string}',
      (ctx, args) => _pending(
        'a part file of {int} MB exists with the validator {string}',
      ),
    )
    ..define(
      'a position is saved while downloading',
      (ctx, args) => _pending('a position is saved while downloading'),
    )
    ..define(
      'a progress ring with {string} on the trailing side',
      (ctx, args) =>
          _pending('a progress ring with {string} on the trailing side'),
    )
    ..define(
      'a redirect crosses to another allowlisted host',
      (ctx, args) => _pending('a redirect crosses to another allowlisted host'),
    )
    ..define(
      'a request returns {int} before expiresAt',
      (ctx, args) => _pending('a request returns {int} before expiresAt'),
    )
    ..define(
      'a screen reader user focuses the island',
      (ctx, args) => _pending('a screen reader user focuses the island'),
    )
    ..define(
      'a search for the same title shows {string}',
      (ctx, args) => _pending('a search for the same title shows {string}'),
    )
    ..define(
      'a title with {int} files is enqueued and started',
      (ctx, args) =>
          _pending('a title with {int} files is enqueued and started'),
    )
    ..define(
      'a write fails because the disk is full',
      (ctx, args) => _pending('a write fails because the disk is full'),
    )
    ..define(
      'a {int} GB book is enqueued',
      (ctx, args) => _pending('a {int} GB book is enqueued'),
    )
    ..define(
      'active entries resume when allowed',
      (ctx, args) => _pending('active entries resume when allowed'),
    )
    ..define(
      'addCompletedDownload is called once with the files in order, chapter titles and the source recorded',
      (ctx, args) => _pending(
        'addCompletedDownload is called once with the files in order, chapter titles and the source recorded',
      ),
    )
    ..define(
      'an active title finishes',
      (ctx, args) => _pending('an active title finishes'),
    )
    ..define(
      'an active title is paused',
      (ctx, args) => _pending('an active title is paused'),
    )
    ..define(
      'an allowlisted host name resolves to a private address',
      (ctx, args) =>
          _pending('an allowlisted host name resolves to a private address'),
    )
    ..define(
      'an audiobook is enqueued',
      (ctx, args) => _pending('an audiobook is enqueued'),
    )
    ..define(
      'an entry paused for storage',
      (ctx, args) => _pending('an entry paused for storage'),
    )
    ..define(
      'an entry shows {string}',
      (ctx, args) => _pending('an entry shows {string}'),
    )
    ..define(
      'an iPhone without a Dynamic Island',
      (ctx, args) => _pending('an iPhone without a Dynamic Island'),
    )
    ..define(
      'an {string} file that fails tag verification',
      (ctx, args) => _pending('an {string} file that fails tag verification'),
    )
    ..define(
      'another app also has a live activity',
      (ctx, args) => _pending('another app also has a live activity'),
    )
    ..define(
      'any entry, notification or log is produced for the download',
      (ctx, args) => _pending(
        'any entry, notification or log is produced for the download',
      ),
    )
    ..define('both are active', (ctx, args) => _pending('both are active'))
    ..define('cleanup runs', (ctx, args) => _pending('cleanup runs'))
    ..define(
      'data is deleted only after the user confirms',
      (ctx, args) => _pending('data is deleted only after the user confirms'),
    )
    ..define(
      'each descriptor is rejected as {string}',
      (ctx, args) => _pending('each descriptor is rejected as {string}'),
    )
    ..define(
      'every request fails with a transient network error',
      (ctx, args) =>
          _pending('every request fails with a transient network error'),
    )
    ..define(
      'file {int} starts only after file {int} is complete',
      (ctx, args) =>
          _pending('file {int} starts only after file {int} is complete'),
    )
    ..define(
      'getDownload is called first',
      (ctx, args) => _pending('getDownload is called first'),
    )
    ..define(
      'getDownload rejects with {string}',
      (ctx, args) => _pending('getDownload rejects with {string}'),
    )
    ..define(
      'hand-off is re-run once',
      (ctx, args) => _pending('hand-off is re-run once'),
    )
    ..define(
      'iOS and a download started in the app',
      (ctx, args) => _pending('iOS and a download started in the app'),
    )
    ..define(
      'iOS {int} or later',
      (ctx, args) => _pending('iOS {int} or later'),
    )
    ..define(
      'iOS {string} to {string}',
      (ctx, args) => _pending('iOS {string} to {string}'),
    )
    ..define(
      'it announces the title, percent complete and the available actions',
      (ctx, args) => _pending(
        'it announces the title, percent complete and the available actions',
      ),
    )
    ..define(
      'it continues from the saved offset, not from zero',
      (ctx, args) =>
          _pending('it continues from the saved offset, not from zero'),
    )
    ..define(
      'it is marked verified',
      (ctx, args) => _pending('it is marked verified'),
    )
    ..define('it is not started', (ctx, args) => _pending('it is not started'))
    ..define(
      'it shows {string} with the action {string}',
      (ctx, args) => _pending('it shows {string} with the action {string}'),
    )
    ..define(
      'its part files, temporary files and keys are deleted',
      (ctx, args) =>
          _pending('its part files, temporary files and keys are deleted'),
    )
    ..define(
      'its slot is given to the next waiting title',
      (ctx, args) => _pending('its slot is given to the next waiting title'),
    )
    ..define(
      'its source shows the plugin name {string}',
      (ctx, args) => _pending('its source shows the plugin name {string}'),
    )
    ..define(
      'no connection is made to the private address',
      (ctx, args) => _pending('no connection is made to the private address'),
    )
    ..define(
      'no decryption step runs',
      (ctx, args) => _pending('no decryption step runs'),
    )
    ..define(
      'no file under the library storage root is removed',
      (ctx, args) =>
          _pending('no file under the library storage root is removed'),
    )
    ..define(
      'no plugin call is made',
      (ctx, args) => _pending('no plugin call is made'),
    )
    ..define(
      'no second entry is created',
      (ctx, args) => _pending('no second entry is created'),
    )
    ..define(
      'no transfer starts',
      (ctx, args) => _pending('no transfer starts'),
    )
    ..define(
      'none contains key or IV bytes',
      (ctx, args) => _pending('none contains key or IV bytes'),
    )
    ..define(
      'nothing is cancelled before the user confirms',
      (ctx, args) => _pending('nothing is cancelled before the user confirms'),
    )
    ..define(
      'only file {int} onward is transferred',
      (ctx, args) => _pending('only file {int} onward is transferred'),
    )
    ..define(
      'only the lock screen presentation is used',
      (ctx, args) => _pending('only the lock screen presentation is used'),
    )
    ..define(
      'paused entries stay paused',
      (ctx, args) => _pending('paused entries stay paused'),
    )
    ..define(
      'playback continues at the same position from the library copy',
      (ctx, args) => _pending(
        'playback continues at the same position from the library copy',
      ),
    )
    ..define(
      'playback of completed files continues until they end',
      (ctx, args) =>
          _pending('playback of completed files continues until they end'),
    )
    ..define(
      'playback reaches the end of the last complete file',
      (ctx, args) =>
          _pending('playback reaches the end of the last complete file'),
    )
    ..define(
      'playback then stops with {string}',
      (ctx, args) => _pending('playback then stops with {string}'),
    )
    ..define(
      'tapping Pause pauses the download without opening the app',
      (ctx, args) =>
          _pending('tapping Pause pauses the download without opening the app'),
    )
    ..define(
      'tapping it opens the Downloads tab',
      (ctx, args) => _pending('tapping it opens the Downloads tab'),
    )
    ..define(
      'that entry proceeds on cellular once',
      (ctx, args) => _pending('that entry proceeds on cellular once'),
    )
    ..define(
      'the Dynamic Island shows compact progress',
      (ctx, args) => _pending('the Dynamic Island shows compact progress'),
    )
    ..define(
      'the app opens its cancel confirmation',
      (ctx, args) => _pending('the app opens its cancel confirmation'),
    )
    ..define(
      'the app restarts between the last file finishing and hand-off confirmation',
      (ctx, args) => _pending(
        'the app restarts between the last file finishing and hand-off confirmation',
      ),
    )
    ..define('the app starts', (ctx, args) => _pending('the app starts'))
    ..define(
      'the audiobook is played from its first file',
      (ctx, args) => _pending('the audiobook is played from its first file'),
    )
    ..define(
      'the book appears in the library',
      (ctx, args) => _pending('the book appears in the library'),
    )
    ..define(
      'the book is handed off with files only',
      (ctx, args) => _pending('the book is handed off with files only'),
    )
    ..define(
      'the connection drops after {int} MB',
      (ctx, args) => _pending('the connection drops after {int} MB'),
    )
    ..define(
      'the database says a file is partial but its part file is gone',
      (ctx, args) => _pending(
        'the database says a file is partial but its part file is gone',
      ),
    )
    ..define(
      'the descriptor carries the header {string}',
      (ctx, args) => _pending('the descriptor carries the header {string}'),
    )
    ..define(
      'the descriptor expired',
      (ctx, args) => _pending('the descriptor expired'),
    )
    ..define(
      'the descriptor is refreshed',
      (ctx, args) => _pending('the descriptor is refreshed'),
    )
    ..define(
      'the device has {int} GB free',
      (ctx, args) => _pending('the device has {int} GB free'),
    )
    ..define(
      'the device is locked',
      (ctx, args) => _pending('the device is locked'),
    )
    ..define(
      'the device is on cellular with Wi-Fi only on',
      (ctx, args) => _pending('the device is on cellular with Wi-Fi only on'),
    )
    ..define(
      'the device joins Wi-Fi',
      (ctx, args) => _pending('the device joins Wi-Fi'),
    )
    ..define(
      'the device reboots with paused and active entries',
      (ctx, args) =>
          _pending('the device reboots with paused and active entries'),
    )
    ..define(
      'the download completes during playback',
      (ctx, args) => _pending('the download completes during playback'),
    )
    ..define(
      'the download completes or is cancelled',
      (ctx, args) => _pending('the download completes or is cancelled'),
    )
    ..define(
      'the download finishes while the activity is shown',
      (ctx, args) =>
          _pending('the download finishes while the activity is shown'),
    )
    ..define(
      'the download is handed off to the library',
      (ctx, args) => _pending('the download is handed off to the library'),
    )
    ..define(
      'the download of {string} is at {int} percent',
      (ctx, args) => _pending('the download of {string} is at {int} percent'),
    )
    ..define(
      'the download of {string} is paused at a saved offset of {int} MB',
      (ctx, args) => _pending(
        'the download of {string} is paused at a saved offset of {int} MB',
      ),
    )
    ..define(
      'the download proceeds on cellular',
      (ctx, args) => _pending('the download proceeds on cellular'),
    )
    ..define(
      'the entry and its {int} file rows are stored before the first byte is requested',
      (ctx, args) => _pending(
        'the entry and its {int} file rows are stored before the first byte is requested',
      ),
    )
    ..define(
      'the entry does not fail',
      (ctx, args) => _pending('the entry does not fail'),
    )
    ..define(
      'the entry does not retry on its own',
      (ctx, args) => _pending('the entry does not retry on its own'),
    )
    ..define(
      'the entry is removed',
      (ctx, args) => _pending('the entry is removed'),
    )
    ..define(
      'the entry is retried',
      (ctx, args) => _pending('the entry is retried'),
    )
    ..define(
      'the entry is still removed',
      (ctx, args) => _pending('the entry is still removed'),
    )
    ..define(
      'the entry moves to Finished',
      (ctx, args) => _pending('the entry moves to Finished'),
    )
    ..define(
      'the entry moves to {string} with the action {string}',
      (ctx, args) =>
          _pending('the entry moves to {string} with the action {string}'),
    )
    ..define(
      'the entry pauses with the storage message',
      (ctx, args) => _pending('the entry pauses with the storage message'),
    )
    ..define(
      'the entry resumes automatically',
      (ctx, args) => _pending('the entry resumes automatically'),
    )
    ..define(
      'the entry shows {string}',
      (ctx, args) => _pending('the entry shows {string}'),
    )
    ..define(
      'the entry shows {string} at {int} percent with the action {string}',
      (ctx, args) => _pending(
        'the entry shows {string} at {int} percent with the action {string}',
      ),
    )
    ..define(
      'the entry shows {string} if the refresh also fails',
      (ctx, args) =>
          _pending('the entry shows {string} if the refresh also fails'),
    )
    ..define(
      'the entry shows {string} with the action {string}',
      (ctx, args) =>
          _pending('the entry shows {string} with the action {string}'),
    )
    ..define(
      'the entry then shows {string}',
      (ctx, args) => _pending('the entry then shows {string}'),
    )
    ..define(
      'the fake range server serves a file of {int} MB',
      (ctx, args) =>
          _pending('the fake range server serves a file of {int} MB'),
    )
    ..define(
      'the fake range server serves a file of {int} MB and closes cleanly after {int} MB',
      (ctx, args) => _pending(
        'the fake range server serves a file of {int} MB and closes cleanly after {int} MB',
      ),
    )
    ..define(
      'the fake range server serves a file of {int} MB and ignores range requests',
      (ctx, args) => _pending(
        'the fake range server serves a file of {int} MB and ignores range requests',
      ),
    )
    ..define(
      'the fake range server serves a file of {int} MB declared as {int} MB',
      (ctx, args) => _pending(
        'the fake range server serves a file of {int} MB declared as {int} MB',
      ),
    )
    ..define(
      'the file changes on the server to the validator {string}',
      (ctx, args) =>
          _pending('the file changes on the server to the validator {string}'),
    )
    ..define(
      'the file completes',
      (ctx, args) => _pending('the file completes'),
    )
    ..define(
      'the file completes both times',
      (ctx, args) => _pending('the file completes both times'),
    )
    ..define(
      'the file completes with {int} MB',
      (ctx, args) => _pending('the file completes with {int} MB'),
    )
    ..define(
      'the file is deleted',
      (ctx, args) => _pending('the file is deleted'),
    )
    ..define(
      'the file is discarded',
      (ctx, args) => _pending('the file is discarded'),
    )
    ..define(
      'the file is downloaded',
      (ctx, args) => _pending('the file is downloaded'),
    )
    ..define(
      'the file is not marked complete',
      (ctx, args) => _pending('the file is not marked complete'),
    )
    ..define(
      'the file is stored under a host-generated name inside the downloads directory',
      (ctx, args) => _pending(
        'the file is stored under a host-generated name inside the downloads directory',
      ),
    )
    ..define(
      'the file is treated as interrupted and resumed',
      (ctx, args) => _pending('the file is treated as interrupted and resumed'),
    )
    ..define(
      'the file is verified, decrypted and recorded exactly once',
      (ctx, args) =>
          _pending('the file is verified, decrypted and recorded exactly once'),
    )
    ..define(
      'the file restarts from zero',
      (ctx, args) => _pending('the file restarts from zero'),
    )
    ..define(
      'the files are kept',
      (ctx, args) => _pending('the files are kept'),
    )
    ..define(
      'the global setting is Wi-Fi only',
      (ctx, args) => _pending('the global setting is Wi-Fi only'),
    )
    ..define(
      'the header {string} is not sent to the new host',
      (ctx, args) =>
          _pending('the header {string} is not sent to the new host'),
    )
    ..define(
      'the island briefly expands with the title, {string} and a Play action on iOS {int} or later',
      (ctx, args) => _pending(
        'the island briefly expands with the title, {string} and a Play action on iOS {int} or later',
      ),
    )
    ..define(
      'the island shows the Golpo mark on the leading side',
      (ctx, args) =>
          _pending('the island shows the Golpo mark on the leading side'),
    )
    ..define(
      'the key is no longer in secure storage',
      (ctx, args) => _pending('the key is no longer in secure storage'),
    )
    ..define(
      'the last file of a book is verified',
      (ctx, args) => _pending('the last file of a book is verified'),
    )
    ..define(
      'the library book has the book id assigned at enqueue',
      (ctx, args) =>
          _pending('the library book has the book id assigned at enqueue'),
    )
    ..define(
      'the library derives chapters itself',
      (ctx, args) => _pending('the library derives chapters itself'),
    )
    ..define(
      'the library holds one copy',
      (ctx, args) => _pending('the library holds one copy'),
    )
    ..define(
      'the library receives plain audio that matches the fixture plaintext',
      (ctx, args) => _pending(
        'the library receives plain audio that matches the fixture plaintext',
      ),
    )
    ..define(
      'the library storage root holds files',
      (ctx, args) => _pending('the library storage root holds files'),
    )
    ..define(
      'the lock screen shows the title, a progress bar, percent and {string}',
      (ctx, args) => _pending(
        'the lock screen shows the title, a progress bar, percent and {string}',
      ),
    )
    ..define(
      'the manager reconciles the part file length',
      (ctx, args) => _pending('the manager reconciles the part file length'),
    )
    ..define(
      'the manager refreshes once and retries',
      (ctx, args) => _pending('the manager refreshes once and retries'),
    )
    ..define(
      'the manager retries {int} times with exponential backoff',
      (ctx, args) =>
          _pending('the manager retries {int} times with exponential backoff'),
    )
    ..define(
      'the network returns and the transfer resumes',
      (ctx, args) => _pending('the network returns and the transfer resumes'),
    )
    ..define(
      'the next request asks for bytes from {int} MB',
      (ctx, args) => _pending('the next request asks for bytes from {int} MB'),
    )
    ..define(
      'the notification shows percent and title',
      (ctx, args) => _pending('the notification shows percent and title'),
    )
    ..define(
      'the oldest queued title starts',
      (ctx, args) => _pending('the oldest queued title starts'),
    )
    ..define(
      'the output is deleted',
      (ctx, args) => _pending('the output is deleted'),
    )
    ..define(
      'the part file is deleted',
      (ctx, args) => _pending('the part file is deleted'),
    )
    ..define(
      'the part file is discarded',
      (ctx, args) => _pending('the part file is discarded'),
    )
    ..define(
      'the part file is retried at next launch',
      (ctx, args) => _pending('the part file is retried at next launch'),
    )
    ..define(
      'the part file is truncated',
      (ctx, args) => _pending('the part file is truncated'),
    )
    ..define(
      'the partial data is kept',
      (ctx, args) => _pending('the partial data is kept'),
    )
    ..define(
      'the player is playing file {int}',
      (ctx, args) => _pending('the player is playing file {int}'),
    )
    ..define(
      'the player resumes automatically when the next file completes',
      (ctx, args) => _pending(
        'the player resumes automatically when the next file completes',
      ),
    )
    ..define('the player waits', (ctx, args) => _pending('the player waits'))
    ..define(
      'the plugin {string} is set to {string}',
      (ctx, args) => _pending('the plugin {string} is set to {string}'),
    )
    ..define(
      'the process dies at {int} MB of a file',
      (ctx, args) => _pending('the process dies at {int} MB of a file'),
    )
    ..define('the queue is full', (ctx, args) => _pending('the queue is full'))
    ..define(
      'the redirect is not followed',
      (ctx, args) => _pending('the redirect is not followed'),
    )
    ..define(
      'the refreshed descriptor is rejected',
      (ctx, args) => _pending('the refreshed descriptor is rejected'),
    )
    ..define(
      'the refreshed descriptor lists different sizes or a different file count',
      (ctx, args) => _pending(
        'the refreshed descriptor lists different sizes or a different file count',
      ),
    )
    ..define(
      'the same information is shown with no buttons',
      (ctx, args) => _pending('the same information is shown with no buttons'),
    )
    ..define(
      'the saved position is kept',
      (ctx, args) => _pending('the saved position is kept'),
    )
    ..define(
      'the server answers with status {int} and the whole body',
      (ctx, args) =>
          _pending('the server answers with status {int} and the whole body'),
    )
    ..define(
      'the settings are unchanged',
      (ctx, args) => _pending('the settings are unchanged'),
    )
    ..define(
      'the system finished a file transfer while the app process was not running',
      (ctx, args) => _pending(
        'the system finished a file transfer while the app process was not running',
      ),
    )
    ..define(
      'the title {string} is enqueued again',
      (ctx, args) => _pending('the title {string} is enqueued again'),
    )
    ..define(
      'the title {string} is queued',
      (ctx, args) => _pending('the title {string} is queued'),
    )
    ..define(
      'the title, queued count, progress bar, bytes, time left, Pause and Cancel are shown',
      (ctx, args) => _pending(
        'the title, queued count, progress bar, bytes, time left, Pause and Cancel are shown',
      ),
    )
    ..define(
      'the titles {string}, {string} and {string} are enqueued',
      (ctx, args) =>
          _pending('the titles {string}, {string} and {string} are enqueued'),
    )
    ..define(
      'the transfer continues from the saved offset with the new URL',
      (ctx, args) => _pending(
        'the transfer continues from the saved offset with the new URL',
      ),
    )
    ..define(
      'the transfer continues from there',
      (ctx, args) => _pending('the transfer continues from there'),
    )
    ..define(
      'the transfer follows the redirect',
      (ctx, args) => _pending('the transfer follows the redirect'),
    )
    ..define(
      'the transfer is aborted at the declared size plus one byte',
      (ctx, args) => _pending(
        'the transfer is aborted at the declared size plus one byte',
      ),
    )
    ..define(
      'the transfer restarts from zero',
      (ctx, args) => _pending('the transfer restarts from zero'),
    )
    ..define(
      'the transfer resumes',
      (ctx, args) => _pending('the transfer resumes'),
    )
    ..define('the transfer runs', (ctx, args) => _pending('the transfer runs'))
    ..define(
      'the user cancels it',
      (ctx, args) => _pending('the user cancels it'),
    )
    ..define(
      'the user cancels the download while listening',
      (ctx, args) => _pending('the user cancels the download while listening'),
    )
    ..define(
      'the user frees space and returns to the app',
      (ctx, args) => _pending('the user frees space and returns to the app'),
    )
    ..define(
      'the user is told {string}',
      (ctx, args) => _pending('the user is told {string}'),
    )
    ..define(
      'the user leaves the app',
      (ctx, args) => _pending('the user leaves the app'),
    )
    ..define(
      'the user leaves the app during the download',
      (ctx, args) => _pending('the user leaves the app during the download'),
    )
    ..define(
      'the user pauses the download of {string}',
      (ctx, args) => _pending('the user pauses the download of {string}'),
    )
    ..define(
      'the user resumes the download of {string}',
      (ctx, args) => _pending('the user resumes the download of {string}'),
    )
    ..define(
      'the user taps Cancel in the expanded island',
      (ctx, args) => _pending('the user taps Cancel in the expanded island'),
    )
    ..define(
      'the user taps {string} on that entry',
      (ctx, args) => _pending('the user taps {string} on that entry'),
    )
    ..define(
      'the user taps {string} on {string}',
      (ctx, args) => _pending('the user taps {string} on {string}'),
    )
    ..define(
      'the user touches and holds the island',
      (ctx, args) => _pending('the user touches and holds the island'),
    )
    ..define(
      'the verified file is moved into place',
      (ctx, args) => _pending('the verified file is moved into place'),
    )
    ..define(
      'they start in the order they were added as slots free',
      (ctx, args) =>
          _pending('they start in the order they were added as slots free'),
    )
    ..define(
      'transfer continues',
      (ctx, args) => _pending('transfer continues'),
    )
    ..define('transfer stops', (ctx, args) => _pending('transfer stops'))
    ..define(
      'waiting entries start without user action',
      (ctx, args) => _pending('waiting entries start without user action'),
    )
    ..define(
      '{int} titles are active and {int} titles are queued',
      (ctx, args) =>
          _pending('{int} titles are active and {int} titles are queued'),
    )
    ..define(
      '{int} titles are enqueued',
      (ctx, args) => _pending('{int} titles are enqueued'),
    );
}
