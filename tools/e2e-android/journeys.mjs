// The journeys `make e2e-android` and `make e2e-ios` run, in order: the names of
// app/integration_test/e2e/journeys.dart (the script's test compares the two), each with the longest it may take.
// `profile` marks those that also run in a profile build (MODE=profile, Android). `skip` names the platform a
// journey cannot run on, with the reason, which the command prints: nothing is left out silently. `emulator` marks those
// that need the mock store on this computer: they run with TARGET=emulator only, and nothing else does.
const NEEDS_STORE = {
  android: 'it needs the mock store on this computer, which an emulator reaches: make e2e-android TARGET=emulator',
  ios: 'on a simulator it comes with add-reference-plugins task 6.7',
};

export const JOURNEYS = [
  { name: 'playback', minutes: 5 },
  { name: 'estimate', minutes: 10 },
  { name: 'text-reader-perf', minutes: 10 },
  { name: 'text-scroll', minutes: 5, profile: true, skip: { ios: 'the frames of a simulator say nothing about an iPhone' } },
  { name: 'grouping', minutes: 3 },
  { name: 'incoming-files', minutes: 3 },
  { name: 'ios-link', minutes: 5, skip: { android: 'it links files through the bookmarks of iOS; Android links through its own document access' } },
  { name: 'ios-linked-playback', minutes: 5, skip: { android: 'it plays files linked through the bookmarks of iOS; Android plays through its own document access' } },
  { name: 'ios-keyboard', minutes: 3, skip: { android: 'it is about the keyboard of an iPhone; on Android the back gesture closes the keyboard' } },
  { name: 'sign-in-web-view', minutes: 5 },
  { name: 'plugin-sandbox', minutes: 5 },
  { name: 'plugin-journey', minutes: 5 },
  { name: 'search-download-play', minutes: 5 },
  { name: 'download-faults', minutes: 8 },
  { name: 'background-engine', minutes: 5, skip: { ios: "it drives Android's background download engine (WorkManager), which an iPhone does not have" } },
  { name: 'companion-text', minutes: 5 },
  { name: 'companion-text-faults', minutes: 10 },
  { name: 'listening', minutes: 5 },
  {
    name: 'mock-store',
    minutes: 6,
    emulator: true,
    skip: NEEDS_STORE,
  },
  { name: 'mock-store-expired-token', minutes: 6, emulator: true, skip: NEEDS_STORE },
  { name: 'mock-store-rate-limit', minutes: 6, emulator: true, skip: NEEDS_STORE },
  { name: 'mock-store-slow', minutes: 6, emulator: true, skip: NEEDS_STORE },
  { name: 'mock-store-corrupt-file', minutes: 6, emulator: true, skip: NEEDS_STORE },
  { name: 'mock-store-no-credits', minutes: 6, emulator: true, skip: NEEDS_STORE },
  { name: 'mock-store-refused', minutes: 6, emulator: true, skip: NEEDS_STORE },
  {
    name: 'plugin-isolation',
    minutes: 12,
    profile: true,
    skip: { ios: 'its sound probe is Android code, and the frames of a simulator say nothing about an iPhone' },
  },
];
