/// Step definitions for the `book-acquisition` domain features. Every step
/// throws until the task named by its scenario's `@wip` tag (SRD-202 to SRD-208
/// and SRD-214) implements it. The fake account plugins are the declarative
/// fixtures in `test/fixtures/fake_plugins` (see its README).
library;

import 'registry.dart';

Never _pending(String step) => throw UnimplementedError(step);

/// Registers the steps of `features/book-acquisition` tagged `@domain`.
void registerBookAcquisitionSteps(StepRegistry registry) {
  registry
    ..define(
      'a confirmation token was minted for {string} from {string}',
      (ctx, args) => _pending(
        'a confirmation token was minted for {string} from {string}',
      ),
    )
    ..define(
      'a confirmed acquire call fails without an answer the host records an unknown',
      (ctx, args) => _pending(
        'a confirmed acquire call fails without an answer the host records an unknown',
      ),
    )
    ..define(
      'a credit acquisition of {string} from {string} for {int} credit completed',
      (ctx, args) => _pending(
        'a credit acquisition of {string} from {string} for {int} credit completed',
      ),
    )
    ..define(
      'a credit acquisition of {string} from {string} for {int} credit completed with the confirmation token {string}',
      (ctx, args) => _pending(
        'a credit acquisition of {string} from {string} for {int} credit completed with the confirmation token {string}',
      ),
    )
    ..define(
      'a credit acquisition of {string} from {string} for {int} credit completes',
      (ctx, args) => _pending(
        'a credit acquisition of {string} from {string} for {int} credit completes',
      ),
    )
    ..define(
      'a download of {string} is enqueued with the validated descriptor',
      (ctx, args) => _pending(
        'a download of {string} is enqueued with the validated descriptor',
      ),
    )
    ..define(
      'entitlement checking of {string} continues in the background',
      (ctx, args) => _pending(
        'entitlement checking of {string} continues in the background',
      ),
    )
    ..define(
      'no acquisition action is offered',
      (ctx, args) => _pending('no acquisition action is offered'),
    )
    ..define(
      'no acquisition has started',
      (ctx, args) => _pending('no acquisition has started'),
    )
    ..define(
      'no confirmation is shown',
      (ctx, args) => _pending('no confirmation is shown'),
    )
    ..define(
      'no download is enqueued',
      (ctx, args) => _pending('no download is enqueued'),
    )
    ..define(
      'no download or acquisition action is offered',
      (ctx, args) => _pending('no download or acquisition action is offered'),
    )
    ..define(
      'no error dialog is shown',
      (ctx, args) => _pending('no error dialog is shown'),
    )
    ..define('no price is shown', (ctx, args) => _pending('no price is shown'))
    ..define(
      'no purchase action is offered',
      (ctx, args) => _pending('no purchase action is offered'),
    )
    ..define(
      'no purchase is recorded for {string}',
      (ctx, args) => _pending('no purchase is recorded for {string}'),
    )
    ..define(
      'no spend action is offered',
      (ctx, args) => _pending('no spend action is offered'),
    )
    ..define(
      'no spend confirmation is offered again',
      (ctx, args) => _pending('no spend confirmation is offered again'),
    )
    ..define(
      'no spend confirmation is shown',
      (ctx, args) => _pending('no spend confirmation is shown'),
    )
    ..define(
      'nothing is recorded as spent',
      (ctx, args) => _pending('nothing is recorded as spent'),
    )
    ..define(
      'only the method {string} is offered',
      (ctx, args) => _pending('only the method {string} is offered'),
    )
    ..define(
      'that token is presented for {string} from {string}',
      (ctx, args) =>
          _pending('that token is presented for {string} from {string}'),
    )
    ..define(
      'the Downloads list shows {string} as {string}',
      (ctx, args) => _pending('the Downloads list shows {string} as {string}'),
    )
    ..define(
      'the account call of {string} rejects with {string}',
      (ctx, args) =>
          _pending('the account call of {string} rejects with {string}'),
    )
    ..define(
      'the account of {string} has a balance of {int} credits',
      (ctx, args) =>
          _pending('the account of {string} has a balance of {int} credits'),
    )
    ..define(
      'the account of {string} reports the title {string} as owned',
      (ctx, args) => _pending(
        'the account of {string} reports the title {string} as owned',
      ),
    )
    ..define(
      'the account of {string} stays signed out',
      (ctx, args) => _pending('the account of {string} stays signed out'),
    )
    ..define(
      'the acquire call of {string} exceeds its deadline',
      (ctx, args) =>
          _pending('the acquire call of {string} exceeds its deadline'),
    )
    ..define(
      'the acquire call of {string} rejects with {string}',
      (ctx, args) =>
          _pending('the acquire call of {string} rejects with {string}'),
    )
    ..define(
      'the acquire call of {string} rejects with {string} and a reason of {int} characters',
      (ctx, args) => _pending(
        'the acquire call of {string} rejects with {string} and a reason of {int} characters',
      ),
    )
    ..define(
      'the acquire call of {string} rejects with {string} and the reason {string}',
      (ctx, args) => _pending(
        'the acquire call of {string} rejects with {string} and the reason {string}',
      ),
    )
    ..define(
      'the acquire call of {string} resolves with the status {string}',
      (ctx, args) => _pending(
        'the acquire call of {string} resolves with the status {string}',
      ),
    )
    ..define(
      'the acquisition audit log has no attempt for {string}',
      (ctx, args) =>
          _pending('the acquisition audit log has no attempt for {string}'),
    )
    ..define(
      'the acquisition audit log records no completed spend for {string}',
      (ctx, args) => _pending(
        'the acquisition audit log records no completed spend for {string}',
      ),
    )
    ..define(
      'the acquisition audit log records {string} for {string}',
      (ctx, args) =>
          _pending('the acquisition audit log records {string} for {string}'),
    )
    ..define(
      'the acquisition history still lists {string} from {string}',
      (ctx, args) => _pending(
        'the acquisition history still lists {string} from {string}',
      ),
    )
    ..define(
      'the acquisition of {string} from {string} fails with {string}',
      (ctx, args) => _pending(
        'the acquisition of {string} from {string} fails with {string}',
      ),
    )
    ..define(
      'the action {string} is available',
      (ctx, args) => _pending('the action {string} is available'),
    )
    ..define(
      'the audit log holds a record for {string} with the outcome {string} and the code {string}',
      (ctx, args) => _pending(
        'the audit log holds a record for {string} with the outcome {string} and the code {string}',
      ),
    )
    ..define(
      'the audit log holds a record with the time, {string}, {string}, {string} and {string}',
      (ctx, args) => _pending(
        'the audit log holds a record with the time, {string}, {string}, {string} and {string}',
      ),
    )
    ..define(
      'the audit records are exported and logged',
      (ctx, args) => _pending('the audit records are exported and logged'),
    )
    ..define(
      'the balance label reads {string}',
      (ctx, args) => _pending('the balance label reads {string}'),
    )
    ..define(
      'the balance of {string} is refreshed',
      (ctx, args) => _pending('the balance of {string} is refreshed'),
    )
    ..define(
      'the balance of {string} is {int} credits before the user opened {string}',
      (ctx, args) => _pending(
        'the balance of {string} is {int} credits before the user opened {string}',
      ),
    )
    ..define(
      'the confirmation adds the warning {string}',
      (ctx, args) => _pending('the confirmation adds the warning {string}'),
    )
    ..define(
      'the confirmation is shown for {string} from {string} costing {int} credit',
      (ctx, args) => _pending(
        'the confirmation is shown for {string} from {string} costing {int} credit',
      ),
    )
    ..define(
      'the confirmation shows the cost of {int} credits with the notice {string}',
      (ctx, args) => _pending(
        'the confirmation shows the cost of {int} credits with the notice {string}',
      ),
    )
    ..define(
      'the confirmation shows the refreshed cost of {int} credit',
      (ctx, args) =>
          _pending('the confirmation shows the refreshed cost of {int} credit'),
    )
    ..define(
      'the detail message reads {string}',
      (ctx, args) => _pending('the detail message reads {string}'),
    )
    ..define(
      'the detail message reads {string} with the action {string}',
      (ctx, args) => _pending(
        'the detail message reads {string} with the action {string}',
      ),
    )
    ..define(
      'the detail state is {string} with the message {string}',
      (ctx, args) =>
          _pending('the detail state is {string} with the message {string}'),
    )
    ..define(
      'the details call of {string} rejects with {string} and the reason {string}',
      (ctx, args) => _pending(
        'the details call of {string} rejects with {string} and the reason {string}',
      ),
    )
    ..define(
      'the details of {string} from {string} are shown with a refreshed balance',
      (ctx, args) => _pending(
        'the details of {string} from {string} are shown with a refreshed balance',
      ),
    )
    ..define(
      'the details of {string} from {string} include the price {string}',
      (ctx, args) => _pending(
        'the details of {string} from {string} include the price {string}',
      ),
    )
    ..define(
      'the details of {string} from {string} list the acquire methods {string}',
      (ctx, args) => _pending(
        'the details of {string} from {string} list the acquire methods {string}',
      ),
    )
    ..define(
      'the details of {string} from {string} list {int} credit for the method {string}',
      (ctx, args) => _pending(
        'the details of {string} from {string} list {int} credit for the method {string}',
      ),
    )
    ..define(
      'the details of {string} from {string} list {int} credits for the method {string}',
      (ctx, args) => _pending(
        'the details of {string} from {string} list {int} credits for the method {string}',
      ),
    )
    ..define(
      'the details of {string} from {string} now list {int} credits for the method {string}',
      (ctx, args) => _pending(
        'the details of {string} from {string} now list {int} credits for the method {string}',
      ),
    )
    ..define(
      'the download of {string} is enqueued',
      (ctx, args) => _pending('the download of {string} is enqueued'),
    )
    ..define(
      'the download of {string} starts without a second spend',
      (ctx, args) =>
          _pending('the download of {string} starts without a second spend'),
    )
    ..define(
      'the enabled account plugin {string} using the fixture {string}',
      (ctx, args) => _pending(
        'the enabled account plugin {string} using the fixture {string}',
      ),
    )
    ..define(
      'the error is attributed to {string}',
      (ctx, args) => _pending('the error is attributed to {string}'),
    )
    ..define(
      'the getDownload call of {string} rejects with {string}',
      (ctx, args) =>
          _pending('the getDownload call of {string} rejects with {string}'),
    )
    ..define(
      'the getDownload call of {string} rejects with {string} until {int} seconds have passed',
      (ctx, args) => _pending(
        'the getDownload call of {string} rejects with {string} until {int} seconds have passed',
      ),
    )
    ..define(
      'the getDownload call of {string} returns an invalid descriptor',
      (ctx, args) => _pending(
        'the getDownload call of {string} returns an invalid descriptor',
      ),
    )
    ..define(
      'the getDownload call of {string} succeeds with a valid descriptor',
      (ctx, args) => _pending(
        'the getDownload call of {string} succeeds with a valid descriptor',
      ),
    )
    ..define(
      'the header still shows {string} and {string}',
      (ctx, args) => _pending('the header still shows {string} and {string}'),
    )
    ..define(
      'the host calls acquire on {string} exactly once with a token that was not used before',
      (ctx, args) => _pending(
        'the host calls acquire on {string} exactly once with a token that was not used before',
      ),
    )
    ..define(
      'the host is asked to acquire {string} from {string} with the method {string}',
      (ctx, args) => _pending(
        'the host is asked to acquire {string} from {string} with the method {string}',
      ),
    )
    ..define(
      'the host refuses the call',
      (ctx, args) => _pending('the host refuses the call'),
    )
    ..define(
      'the host rejects it as a plugin fault',
      (ctx, args) => _pending('the host rejects it as a plugin fault'),
    )
    ..define(
      'the host treats the details as invalid and shows an error',
      (ctx, args) =>
          _pending('the host treats the details as invalid and shows an error'),
    )
    ..define(
      'the host treats {string} as owned',
      (ctx, args) => _pending('the host treats {string} as owned'),
    )
    ..define(
      'the host verifies {string} with getDownload on {string}',
      (ctx, args) =>
          _pending('the host verifies {string} with getDownload on {string}'),
    )
    ..define(
      'the last known balance of {string} is {int} credits, updated yesterday',
      (ctx, args) => _pending(
        'the last known balance of {string} is {int} credits, updated yesterday',
      ),
    )
    ..define(
      'the next acquire call uses a different token than the first',
      (ctx, args) => _pending(
        'the next acquire call uses a different token than the first',
      ),
    )
    ..define(
      'the plugin {string} is removed',
      (ctx, args) => _pending('the plugin {string} is removed'),
    )
    ..define(
      'the plugin {string} receives a second details call for {string}',
      (ctx, args) => _pending(
        'the plugin {string} receives a second details call for {string}',
      ),
    )
    ..define(
      'the plugin {string} receives exactly {int} acquire call',
      (ctx, args) =>
          _pending('the plugin {string} receives exactly {int} acquire call'),
    )
    ..define(
      'the plugin {string} receives no acquire call',
      (ctx, args) => _pending('the plugin {string} receives no acquire call'),
    )
    ..define(
      'the plugin {string} receives no acquire call until the user confirms',
      (ctx, args) => _pending(
        'the plugin {string} receives no acquire call until the user confirms',
      ),
    )
    ..define(
      'the plugin {string} receives no acquire call until the user taps the action again',
      (ctx, args) => _pending(
        'the plugin {string} receives no acquire call until the user taps the action again',
      ),
    )
    ..define(
      'the primary action explanation is {string}',
      (ctx, args) => _pending('the primary action explanation is {string}'),
    )
    ..define(
      'the primary action is {string}',
      (ctx, args) => _pending('the primary action is {string}'),
    )
    ..define(
      'the reason text is shown as plain text truncated to {int} characters',
      (ctx, args) => _pending(
        'the reason text is shown as plain text truncated to {int} characters',
      ),
    )
    ..define(
      'the refreshed balance of {string} is {int} credits',
      (ctx, args) =>
          _pending('the refreshed balance of {string} is {int} credits'),
    )
    ..define(
      'the user cancels the confirmation',
      (ctx, args) => _pending('the user cancels the confirmation'),
    )
    ..define(
      'the user cancels the sign-in of {string}',
      (ctx, args) => _pending('the user cancels the sign-in of {string}'),
    )
    ..define(
      'the user confirms the confirmation',
      (ctx, args) => _pending('the user confirms the confirmation'),
    )
    ..define(
      'the user double-taps Confirm',
      (ctx, args) => _pending('the user double-taps Confirm'),
    )
    ..define(
      'the user leaves the details screen',
      (ctx, args) => _pending('the user leaves the details screen'),
    )
    ..define(
      'the user opened the details of {string} from {string}',
      (ctx, args) =>
          _pending('the user opened the details of {string} from {string}'),
    )
    ..define(
      'the user opens the details of {string} from {string}',
      (ctx, args) =>
          _pending('the user opens the details of {string} from {string}'),
    )
    ..define(
      'the user signs in to {string} successfully',
      (ctx, args) => _pending('the user signs in to {string} successfully'),
    )
    ..define(
      'the user tapped {string}',
      (ctx, args) => _pending('the user tapped {string}'),
    )
    ..define(
      'the user tapped {string} and confirmed',
      (ctx, args) => _pending('the user tapped {string} and confirmed'),
    )
    ..define(
      'the user taps {string}',
      (ctx, args) => _pending('the user taps {string}'),
    )
    ..define(
      'the user taps {string} and confirms',
      (ctx, args) => _pending('the user taps {string} and confirms'),
    )
    ..define(
      'they contain no confirmation token, cookie or secure-storage value',
      (ctx, args) => _pending(
        'they contain no confirmation token, cookie or secure-storage value',
      ),
    )
    ..define(
      '{int} seconds pass on the acquisition clock',
      (ctx, args) => _pending('{int} seconds pass on the acquisition clock'),
    );
}
