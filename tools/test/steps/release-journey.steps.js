import { Given } from '@cucumber/cucumber';

// Steps of features/open-distribution-android/release_journey.feature and features/open-distribution-ios/release_journey.feature
// (task OPN-501). The scenarios tagged @owner-run are done by the owner and never run; the @wip @OPN-505 ones are
// deferred. Every step here is a stub that fails with "pending (OPN-505)": task 5.5 (OPN-505) makes the steps of the
// deferred scenarios real, against the published pre-release and the emulator. Cucumber matches a step by its text
// whatever its keyword, so each text is registered once.

const escape = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const stub = (text) => Given(new RegExp(`^${escape(text)}$`), () => {
  throw new Error(`pending (OPN-505): ${text}`);
});

stub("the owner approves the notes, tags the commit as pre-release v0.1.0-rc.1, has it prepared and signs the four APKs with the release key on the Mac");
stub("the signed files are the four APKs of the release, and no hosted service built or signed anything");
stub("the owner publishes v0.1.0-rc.1 with the publishing token from the Mac");
stub("the public releases page shows v0.1.0-rc.1 marked as a pre-release with its four APKs, the IPA, the checksums and the signatures");
stub("the latest release of the repository is still none");
stub("the published pre-release v0.1.0-rc.1 is checked the way a stranger would check it");
stub("every asset is public, the checksums and signatures verify and every APK carries the published fingerprint");
stub("the source is unchanged and the secret scan of the releases repository is clean");
stub("the store build is installed on the emulator with a book in its library");
stub("the published APK of v0.1.0-rc.1 for the emulator is installed");
stub("the emulator has both Golpo and Golpo Open, each with its own library, and the store build is untouched");
stub("Golpo Open from the published pre-release runs on the emulator");
stub("the app checks for an update while the pre-release is the only release");
stub("it shows no banner and a manual check says \"You have the latest version\"");
stub("the check for updates is turned off in its settings");
stub("no request goes to the releases repository, also after a restart");
stub("an open build signed with another key is installed on the emulator with a book in its library");
stub("the published APK of v0.1.0-rc.1 is installed over it");
stub("Android refuses it because the signatures differ and the installed app and its library are untouched");
stub("the owner decides what to do with the open app already installed on the tablet");
stub("the release APK is not installed over it, because that copy has another signature, and its library stays");
stub("the owner withdraws v0.1.0-rc.1 with the token from the Mac");
stub("the release is a draft again and no asset, tag or file of it is deleted");
stub("the withdrawn pre-release v0.1.0-rc.1 is checked");
stub("it is a draft, the latest release and the source are unchanged and no asset was deleted");
stub("the pre-release has been withdrawn");
stub("the app on the emulator still opens with its library and announces nothing");
stub("Golpo Open from a pre-release is installed on a device");
stub("the owner publishes the first stable release");
stub("the app shows that version with its notes and a Download button, and downloads nothing until it is tapped");
stub("the owner has the first release prepared and published as pre-release v0.1.0-rc.1 on the Mac");
stub("the release holds the unsigned IPA with its checksum and signature, and nothing was signed for Apple");
stub("the AltStore source is read after the pre-release v0.1.0-rc.1 is published");
stub("it is unchanged, it lists no version for the pre-release and it still passes the pinned schema");
stub("the owner adds the source address of the install guide in AltStore on the iPhone");
stub("AltStore accepts the source, offers no version of the pre-release, and the owner records what was seen in the install guide");
stub("the AltStore source is read after the pre-release v0.1.0-rc.1 is withdrawn");
stub("it is the same as before the release and it still passes the pinned schema");
stub("the source lists that version first with a download URL to its IPA and AltStore on the iPhone offers it");
