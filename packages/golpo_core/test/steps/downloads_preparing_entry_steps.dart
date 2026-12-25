/// Step stubs for the preparing-entry scenarios of `features/downloads`
/// (`preparing-entry-rules.feature` and the restart scenario of
/// `preparing-rules.feature`; add-librivox-debrid design D15, written by
/// DBR-701). Every step fails until DBR-704 replaces it with a real one.
library;

import 'registry.dart';

Never _pending(String step) => throw UnimplementedError(step);

/// Registers the preparing-entry steps (all stubs until DBR-704).
void registerDownloadsPreparingEntrySteps(StepRegistry registry) {
  const steps = [
    'the entry of that title is shown as preparing',
    'one getDownload call is made for that title at once, without a tap',
    'the next getDownload returns a descriptor the host accepts',
    'the preparing entry keeps its id and book id and is queued with its '
        'files',
    'the queue holds one entry for that title',
    'the download of that title is started again',
    'one poll runs for that title',
    'the app is opened again {int} minutes after the first preparing answer '
        'and getDownload still answers preparing',
    'exactly one getDownload call is made after opening',
    'the entry needs attention with {string} and the fixes {string}, '
        '{string} and {string}',
    'the preparing entry of {string} needs attention with {string}',
    '{string} is chosen for that entry',
    'the {int} minute cap starts again',
    'the next getDownload fails with {string}',
    'the entry needs attention with the fixes {string} and {string}',
    'getDownload has been called again',
    'the entry waits for Wi-Fi',
  ];
  for (final step in steps) {
    registry.define(step, (ctx, args) => _pending(step));
  }
}
