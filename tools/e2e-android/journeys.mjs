// The journeys `make e2e-android` runs, in order: the names of app/integration_test/e2e/journeys.dart (the
// script's test compares the two), each with the longest it may take;
// `profile` marks those that also run in a profile build (MODE=profile).
export const JOURNEYS = [
  { name: 'playback', minutes: 5 },
  { name: 'estimate', minutes: 10 },
  { name: 'text-reader-perf', minutes: 10 },
  { name: 'incoming-files', minutes: 3 },
  { name: 'sign-in-web-view', minutes: 5 },
  { name: 'plugin-sandbox', minutes: 5 },
  { name: 'search-download-play', minutes: 5 },
  { name: 'background-engine', minutes: 5 },
  { name: 'companion-text', minutes: 5 },
  { name: 'plugin-isolation', minutes: 12, profile: true },
];
