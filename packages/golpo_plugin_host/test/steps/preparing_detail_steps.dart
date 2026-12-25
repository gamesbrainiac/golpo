/// Step stubs for `features/plugin-host-api/preparing-detail.feature`
/// (add-librivox-debrid design D15; written by DBR-701). Every step fails
/// until DBR-702 replaces it with a real one that drives the gateway.
library;

import 'package:golpo_bdd/golpo_bdd.dart';

Never _pending(String step) => throw UnimplementedError(step);

/// Registers the preparing-detail steps (all stubs until DBR-702).
void registerPreparingDetailSteps(StepRegistry registry) {
  const steps = [
    'a plugin declaring apiVersion {string} whose getDownload rejects with '
        '{string}, retryAfterSeconds {int} and a preparing detail',
    'the host calls getDownload through the gateway',
    'the failure is {string} with retryAfterSeconds {int}',
    'the failure carries no preparing detail',
    'the LibriVox plugin declares apiVersion {string} and its {string} '
        'setting has an option labelled {string}',
    'its getDownload rejects with {string}, retryAfterSeconds {int} and '
        'preparing provider {string}, progress {double} and stage {string}',
    "the failure's preparing detail is provider {string}, progress {double} "
        'and stage {string}',
    "the failure's preparing detail has no provider, progress {double} and "
        'stage {string}',
    'its getDownload rejects with a preparing provider of {string} followed '
        'by U+202E and more text',
    "the failure's preparing detail has no provider",
    'the LibriVox plugin declares apiVersion {string} and the user has set '
        '{string}',
    'its getDownload rejects with a preparing provider that contains the '
        'value of {string}',
    'the value of {string} is in no log entry of the plugin',
    'its getDownload rejects with preparing progress values 1.5, -0.1 and '
        'NaN in turn',
    'the host calls getDownload through the gateway for each',
    "no failure's preparing detail has a progress",
    'its getDownload rejects with {string}, retryAfterSeconds {int} and '
        'preparing stage {string}',
    "the failure's preparing detail has no stage",
    'its getDownload rejects with {string} and a preparing detail, and then '
        'with {string} without retryAfterSeconds and a preparing detail',
    'no failure carries a preparing detail',
  ];
  for (final step in steps) {
    registry.define(step, (ctx, args) => _pending(step));
  }
}
