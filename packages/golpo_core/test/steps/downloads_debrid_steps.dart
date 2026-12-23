/// Step definitions for the `@domain` scenarios of the downloads delta of
/// `add-librivox-debrid` (the "Preparing download" rules, files whose address
/// carries a secret, and a refresh that changes a file's domain). Every step
/// fails until the task named by its scenario's `@wip` tag (DBR-202, DBR-204
/// to DBR-207) implements it.
library;

import 'registry.dart';

Never _pending(String step) => throw UnimplementedError(step);

/// Registers the steps of the debrid scenarios of `features/downloads`.
void registerDownloadsDebridSteps(StepRegistry registry) {
  void pending(String step) =>
      registry.define(step, (ctx, args) => _pending(step));

  // preparing-rules.feature (DBR-202)
  pending('a download step for {string} with a fake clock');
  pending('the first getDownload fails with {string} and no retryAfterSeconds');
  pending('the download step runs');
  pending('the download step ends with {string} and the action {string}');
  pending('getDownload is called once');
  pending('the download step is showing {string}');
  pending('the app is closed and opened again');
  pending(
    'no getDownload call is made for that title until the user taps {string}',
  );

  // secret-urls.feature (DBR-204, DBR-206, DBR-207)
  pending('a file URL on {string} carries the registered key of {string}');
  pending('that URL redirects to {string}');
  pending('the hop is refused with {string}');
  pending('no request reaches {string}');
  pending('the file fails as for any refused redirect');
  pending('the hop is followed');
  pending('a download whose file URLs carry a token');
  pending('the download is handed to the library');
  pending("no URL of it remains in the manager's memory");
  pending('no URL of it remains in the Android request store');
  pending('no URL of it remains in the iOS journal');
  pending('a second such download of another plugin');
  pending('the first download is cancelled');
  pending('the plugin of the second download is removed while it runs');
  pending("no URL of either remains in the manager's memory");
  pending('no URL of either remains in the Android request store');
  pending('a download whose file URL has {string}');
  pending(
    'the download succeeds, fails with 403, meets a refused redirect, '
    'and fails',
  );
  pending("the sentinel appears in none of the three engines' logs");
  pending(
    'the sentinel appears in neither the plugin activity log nor its export',
  );
  pending('the sentinel appears in none of the Downloads tab texts and labels');
  pending('the sentinel is not in a backup made afterwards');

  // refresh-domain-change.feature (DBR-205)
  pending(
    'files 1 to 4 are complete and file 5 is half downloaded from {string}',
  );
  pending('a refresh gives file 5 a URL on {string}');
  pending('file 5 starts again from byte 0');
  pending('files 1 to 4 stay complete');
}
