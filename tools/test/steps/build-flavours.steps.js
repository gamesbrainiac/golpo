import { Given } from '@cucumber/cucumber';

// Steps of the @build-flavours @tooling scenarios (task OPN-101). Every step here is a stub that fails
// with "pending (OPN-114)": the implementing tasks of add-open-distribution (OPN-103, OPN-111 to OPN-113,
// OPN-116, OPN-117 and later) replace the stub of each step they need with a real one, and OPN-114
// removes the @wip tags of the scenarios that then pass. Cucumber matches a step by its text whatever its
// keyword, so each text is registered once.

const stub = (text, pattern) => Given(new RegExp(pattern), () => {
  throw new Error(`pending (OPN-114): ${text}`);
});

stub("CI inspects the application or bundle id of each", "^CI inspects the application or bundle id of each$");
stub("CI reports a separate result for the open Android build and test run", "^CI reports a separate result for the open Android build and test run$");
stub("CI reports a separate result for the store Android build and test run", "^CI reports a separate result for the store Android build and test run$");
stub("a build is started without naming a flavour", "^a build is started without naming a flavour$");
stub("a build names the flavour \"beta\"", "^a build names the flavour \"([^\"]*)\"$");
stub("a build sets the \"store\" flavour with store-safe mode \"off\"", "^a build sets the \"([^\"]*)\" flavour with store-safe mode \"([^\"]*)\"$");
stub("a built open package and a built store package", "^a built open package and a built store package$");
stub("a change that breaks only the open flavour", "^a change that breaks only the open flavour$");
stub("a clean checkout", "^a clean checkout$");
stub("a clean store artefact", "^a clean store artefact$");
stub("a complete open artefact", "^a complete open artefact$");
stub("a developer runs the build for the \"open\" flavour", "^a developer runs the build for the \"([^\"]*)\" flavour$");
stub("a device that has the store build with a library", "^a device that has the store build with a library$");
stub("a pull request is opened", "^a pull request is opened$");
stub("a store artefact", "^a store artefact$");
stub("a store artefact in which open-only code is reachable", "^a store artefact in which open-only code is reachable$");
stub("both appear with the names \"Golpo\" and \"Golpo Open\"", "^both appear with the names \"([^\"]*)\" and \"([^\"]*)\"$");
stub("both apps are on the home screen", "^both apps are on the home screen$");
stub("each command succeeds", "^each command succeeds$");
stub("each produces the artefact the document names", "^each produces the artefact the document names$");
stub("it finds all the open-only symbols", "^it finds all the open-only symbols$");
stub("it finds none of the open-only symbols", "^it finds none of the open-only symbols$");
stub("it is scanned for the releases repository address and the AltStore source address", "^it is scanned for the releases repository address and the AltStore source address$");
stub("it names the leaked symbol", "^it names the leaked symbol$");
stub("it names the open flavour", "^it names the open flavour$");
stub("neither address is present", "^neither address is present$");
stub("neither replaced the other", "^neither replaced the other$");
stub("neither requests access to the storage or secure storage of the other", "^neither requests access to the storage or secure storage of the other$");
stub("no request went to the releases repository", "^no request went to the releases repository$");
stub("the CircleCI configuration", "^the CircleCI configuration$");
stub("the app is produced with store-safe mode off and the open identity", "^the app is produced with store-safe mode off and the open identity$");
stub("the build fails with a message listing the flavours \"store\" and \"open\"", "^the build fails with a message listing the flavours \"([^\"]*)\" and \"([^\"]*)\"$");
stub("the build fails with an error naming the inconsistency", "^the build fails with an error naming the inconsistency$");
stub("the check fails and names the missing size \"xxhdpi\"", "^the check fails and names the missing size \"([^\"]*)\"$");
stub("the commands of docs/flavours.md are executed", "^the commands of docs\\/flavours\\.md are executed$");
stub("the guard test fails", "^the guard test fails$");
stub("the guard test passes", "^the guard test passes$");
stub("the guard test scans it", "^the guard test scans it$");
stub("the icon check runs", "^the icon check runs$");
stub("the manifests of both flavours", "^the manifests of both flavours$");
stub("the open build starts with an empty library and empty settings", "^the open build starts with an empty library and empty settings$");
stub("the open icon carries a visible shape or text badge that the store icon lacks", "^the open icon carries a visible shape or text badge that the store icon lacks$");
stub("the open icon set lacks the density \"xxhdpi\"", "^the open icon set lacks the density \"([^\"]*)\"$");
stub("the open id ends in \".open\"", "^the open id ends in \"([^\"]*)\"$");
stub("the owner compares the two icons", "^the owner compares the two icons$");
stub("the owner installs and opens the open build", "^the owner installs and opens the open build$");
stub("the owner looks at the home screen", "^the owner looks at the home screen$");
stub("the pull request check fails", "^the pull request check fails$");
stub("the pull request checks run", "^the pull request checks run$");
stub("the recorded outbound requests are read", "^the recorded outbound requests are read$");
stub("the store build and the open build are installed on one device", "^the store build and the open build are installed on one device$");
stub("the store build runs its full journey tests", "^the store build runs its full journey tests$");
stub("the store id does not", "^the store id does not$");
stub("they are inspected for shared user ids, queries and app groups", "^they are inspected for shared user ids, queries and app groups$");
