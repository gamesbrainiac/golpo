import { Given } from '@cucumber/cucumber';

// Steps of the @open-distribution-ios @tooling scenarios (task OPN-301). Every step here is a stub that
// fails with "pending (OPN-312)": the implementing tasks of add-open-distribution (OPN-302 to OPN-311 and
// OPN-313) replace the stub of each step they need with a real one, and OPN-312 removes the @wip tags of
// the scenarios that then pass. Cucumber matches a step by its text whatever its keyword, so each text is
// registered once.

const stub = (text, pattern) => Given(new RegExp(pattern), () => {
  throw new Error(`pending (OPN-312): ${text}`);
});

stub("the release pipeline builds iOS", "^the release pipeline builds iOS$");
stub("it produces `golpo-open-<version>.ipa` that contains no signing identity or provisioning profile", "^it produces `golpo-open-<version>\\.ipa` that contains no signing identity or provisioning profile$");
stub("the IPA's bundle id does not end in `.open`", "^the IPA's bundle id does not end in `\\.open`$");
stub("the release check fails", "^the release check fails$");
stub("the source address is requested after a release", "^the source address is requested after a release$");
stub("it returns valid JSON over HTTPS without authentication", "^it returns valid JSON over HTTPS without authentication$");
stub("a pre-release (`-rc.n`) is published", "^a pre-release \\(`-rc\\.n`\\) is published$");
stub("the source is unchanged and the IPA exists only as a GitHub release asset", "^the source is unchanged and the IPA exists only as a GitHub release asset$");
stub("a new stable release is published", "^a new stable release is published$");
stub("the source lists the new version first with a download URL to its IPA", "^the source lists the new version first with a download URL to its IPA$");
stub("the source is read after release 1.4.0", "^the source is read after release 1\\.4\\.0$");
stub("its newest entry has version, date, size equal to the IPA size, a download URL, minimum iOS 16.1 and notes", "^its newest entry has version, date, size equal to the IPA size, a download URL, minimum iOS 16\\.1 and notes$");
stub("the source's permission list is read", "^the source's permission list is read$");
stub("it names each privacy usage and entitlement the app declares, in plain language", "^it names each privacy usage and entitlement the app declares, in plain language$");
stub("a generated source lacks any required field", "^a generated source lacks any required field$");
stub("the release check fails and names the field", "^the release check fails and names the field$");
stub("the generated source is validated", "^the generated source is validated$");
stub("validation passes", "^validation passes$");
stub("a field has the wrong type", "^a field has the wrong type$");
stub("validation fails and the release is not published", "^validation fails and the release is not published$");
stub("the pinned schema file changes", "^the pinned schema file changes$");
stub("the change is flagged for owner review", "^the change is flagged for owner review$");
stub("an entry's size differs from the asset size", "^an entry's size differs from the asset size$");
stub("release 1.5.0 is added", "^release 1\\.5\\.0 is added$");
stub("the entries for earlier non-withdrawn versions remain", "^the entries for earlier non-withdrawn versions remain$");
stub("a reader follows the guide", "^a reader follows the guide$");
stub("it states the 7-day refresh, the active app limit and what happens when a refresh is missed", "^it states the 7-day refresh, the active app limit and what happens when a refresh is missed$");
stub("CI builds a simulator build of the app with the extension target removed", "^CI builds a simulator build of the app with the extension target removed$");
stub("the app launches and the extension-absent journey passes", "^the app launches and the extension-absent journey passes$");
stub("the install guide is read", "^the install guide is read$");
stub("it lists each feature unavailable or reduced when sideloaded and why", "^it lists each feature unavailable or reduced when sideloaded and why$");
stub("the open IPA's entitlements are inspected", "^the open IPA's entitlements are inspected$");
stub("none is required for core features and none depends on remote push", "^none is required for core features and none depends on remote push$");
stub("the source description and the IPA entitlements are inspected", "^the source description and the IPA entitlements are inspected$");
stub("CarPlay does not appear", "^CarPlay does not appear$");
stub("the guide is searched for SideStore", "^the guide is searched for SideStore$");
stub("it says the same source may work but is not tested or supported", "^it says the same source may work but is not tested or supported$");
stub("the source is parsed", "^the source is parsed$");
stub("it lists exactly one app with the open bundle id", "^it lists exactly one app with the open bundle id$");
stub("the extension is installed", "^the extension is installed$");
stub("download progress appears as a Live Activity", "^download progress appears as a Live Activity$");
stub("the app is sent to the background during playback", "^the app is sent to the background during playback$");
stub("audio continues and lock-screen controls respond", "^audio continues and lock-screen controls respond$");
stub("a download is running and the app is backgrounded", "^a download is running and the app is backgrounded$");
stub("it continues or resumes without losing progress", "^it continues or resumes without losing progress$");
stub("a reader follows the guide on a fresh device with AltStore", "^a reader follows the guide on a fresh device with AltStore$");
stub("the steps lead to the app installed from the source", "^the steps lead to the app installed from the source$");
