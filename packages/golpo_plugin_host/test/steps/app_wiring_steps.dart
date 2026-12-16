/// Step definitions for the app wiring scenarios (add-plugin-runtime group 8,
/// written by the plan commit `plg-plan`): "Import-time metadata enrichment"
/// (`features/plugin-host-api/entry-points-metadata-enrichment.feature`) and
/// the domain half of "Plugin host in the app"
/// (`features/plugin-management/plugin-host-start.feature`).
///
/// Every phrase is a stub that throws [UnimplementedError] until the task
/// that implements its scenario (PLG-802, PLG-804, PLG-807, PLG-808)
/// replaces it. "the device is offline" is reused from
/// `signature_steps.dart`, not redefined.
library;

import 'package:golpo_bdd/golpo_bdd.dart';

/// Every new step phrase of the app wiring features, with `{string}`,
/// `{int}` and `{double}` marking parameters. Keywords are not part of a
/// match.
const _appWiringSteps = <String>[
  'a file tagged with the author {string} is imported',
  'a plugin suspended after an unexplained credit drop',
  'a release build whose bundled plugins are signed with the development key',
  'an enabled metadata plugin that takes {int} seconds to answer',
  'an enabled metadata plugin whose answer is held back',
  'an enabled metadata plugin whose best candidate is {string} by {string} with a cover and confidence {double}',
  'an enabled metadata plugin whose best candidate names the author {string} with confidence {double}',
  'no enrichment error is reported',
  'no later lookup is queued for that book',
  'no plugin is installed or loaded',
  'that bundled plugin is not installed again',
  'the book has the candidate\'s cover',
  'the book is in the library before the lookup ends',
  'the book\'s author is {string}',
  'the book\'s title is {string}',
  'the built-in plugin entries list it as removed by the user',
  'the enrichment queue is idle',
  'the held-back lookup returns {string} by {string} with confidence {double}',
  'the import finishes before the lookup ends',
  'the plugin host has seeded the bundled plugins',
  'the plugin host is unavailable with the reason {string}',
  'the plugin host starts',
  'the plugin host starts again',
  'the plugin is still suspended with the same reason',
  'the plugin runs again only after the user re-enables it',
  'the untagged file {string} is imported',
  'the user removes a seeded bundled plugin',
  'the user sets the book\'s author to {string}',
];

/// Registers the app wiring steps, all failing stubs for now.
void registerAppWiringSteps(StepRegistry registry) {
  for (final step in _appWiringSteps) {
    registry.define(step, (ctx, args) {
      throw UnimplementedError(step);
    });
  }
}
