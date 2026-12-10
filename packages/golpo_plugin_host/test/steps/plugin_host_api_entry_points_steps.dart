/// Step definitions for the entry-point `plugin-host-api` feature files
/// (`features/plugin-host-api/entry-points-*.feature`, task PLG-401), run by
/// the plugin host package's domain suite (`domainSuiteOf` in `golpo_bdd`).
///
/// Every phrase is a stub that throws [UnimplementedError] until the task
/// that implements its scenarios (PLG-414, PLG-418 or PLG-423) replaces it, so
/// a scenario that loses its `@wip` tag early fails loudly instead of
/// reporting "undefined". Steps that already exist in the plugin-package,
/// plugin-sandbox or host-services files are reused, not redefined.
library;

import 'package:golpo_bdd/golpo_bdd.dart';

/// Every new step phrase used by the entry-point features, with `{string}`,
/// `{int}` and `{double}` marking parameters. Keywords are not part of a match.
const _entryPointSteps = <String>[
  'a library with books from {string} and {string}',
  'a plugin declaring only the capability {string}',
  'a plugin that throws rate-limited with a retry delay of {int} seconds',
  'a plugin that throws the string {string}',
  'a plugin whose error message contains HTML or a URL',
  'a plugin whose metadata lookup returns {int} candidates',
  'a plugin whose search returns an item with a price availability of {double} {string}',
  'a plugin whose search returns the book {string} with the id {string}',
  'a plugin whose search returns {int} items of which one has no title',
  'a plugin whose search returns {int} valid items and the next page {string}',
  'a plugin whose store no longer lists the id {string}',
  'a signed-in account plugin whose store rejects the stored token',
  'a signed-in account plugin with the display name {string}, {int} credits and {int} owned books',
  'acquire is not called',
  'an account plugin that throws auth-required',
  'an account plugin whose details for {string} have a description, chapters and the acquire method {string}',
  'an account plugin whose user does not own the title {string}',
  'an account plugin with the sign-in domain {string}',
  'an account plugin {string} whose search claims {string} became owned although it was not owned before',
  'an acquire call fails with network',
  'no log entry contains the key bytes',
  'no spend is recorded',
  'progress sync is due',
  'progress sync runs for {string}',
  'pushProgress receives only {string} books',
  'sign-in completes on its sign-in domain',
  'the call is rejected as a plugin-fault',
  'the host accepts the descriptor',
  'the host accepts the descriptor for hand-off to the download manager',
  'the host attempts acquire with the id {string} and the method {string}',
  'the host calls acquire with a new confirmation token, never reusing the spent one',
  'the host calls the entry point {string} on the plugin',
  'the host can request the next page with {string}',
  'the host displays no price',
  'the host displays the message as plain text, truncated to {int} characters',
  'the host does not call that entry point again for {int} seconds',
  'the host does not call the plugin',
  'the host drops that item',
  'the host keeps the first {int} candidates',
  'the host keeps the other {int} results',
  'the host looks up metadata for {string} by {string}',
  'the host offers the acquisition methods instead of downloading',
  'the host offers the action {string}',
  'the host receives signed-in true with the display name {string}, {int} credits and {int} owned books',
  'the host receives the acquire methods {string}',
  'the host receives the description and the chapter list',
  'the host receives up to {int} candidates ordered by confidence',
  'the host receives {int} results',
  'the host records no purchase and shows no spend',
  'the host rejects the descriptor with plugin-fault reason {string}',
  'the host rejects the whole descriptor with plugin-fault reason {string}',
  'the host repeats the same search',
  'the host reports plugin-fault reason {string}',
  'the host requests the account',
  'the host requests the download of {string}',
  'the host retries when connectivity returns',
  'the host searches for the text {string} on the first page',
  'the host shows the account as signed out with the action {string}',
  'the host shows the confirmation again',
  'the host shows the message {string}',
  'the host shows the plugin\'s account as needing sign-in',
  'the key is stored in secure storage tied to the book',
  'the message is attributed to the plugin',
  'the plugin also exports the entry point {string}',
  'the plugin asks to capture the cookie {string}',
  'the plugin has opened its sign-in sheet',
  'the plugin is never offered as an acquisition route',
  'the plugin never receives the typed username or password',
  'the plugin rejects with auth-required',
  'the plugin rejects with not-entitled',
  'the plugin returns a descriptor of {int} MP3 files with sizes and chapter titles',
  'the plugin returns a descriptor with a content key',
  'the plugin returns a descriptor with a file on the domain {string}',
  'the plugin returns a descriptor with the scheme {string} or a decryption function',
  'the plugin returns a descriptor with the scheme {string}, a {int} byte key and a {int} byte IV',
  'the promise rejects with auth-required reason {string}',
  'the promise resolves with that callback address',
  'the result carries only the {string} cookie of that domain',
  'the same book is returned with the id {string}',
  'the title is treated as owned only after the account or the download confirms entitlement',
  'the truncation is logged to the plugin log',
  'the user closes the sign-in sheet',
  'the user completes sign-in and the page redirects to the callback address with {string}',
  'the user dismisses the confirmation sheet',
  'the user taps {string}',
];

/// Registers the plugin-host-api entry-point steps, all failing stubs for now.
void registerPluginHostApiEntryPointSteps(StepRegistry registry) {
  for (final step in _entryPointSteps.toSet()) {
    registry.define(step, (ctx, args) {
      throw UnimplementedError(step);
    });
  }
}
