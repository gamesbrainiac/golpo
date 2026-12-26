import { Given } from '@cucumber/cucumber';

// Steps of the @release-pipeline @tooling scenarios (task OPN-401). Every step here is a stub that
// fails with "pending (OPN-414)": the implementing tasks of add-open-distribution (OPN-402 to OPN-413,
// OPN-415 and OPN-416) replace the stub of each step they need with a real one, and OPN-414 removes the
// @wip tags of the scenarios that then pass. Cucumber matches a step by its text whatever its keyword, so
// each text is registered once. The fake releases API and the fixture repository these steps will drive
// are built by the implementing tasks, not here.

const stub = (text, pattern) => Given(new RegExp(pattern), () => {
  throw new Error(`pending (OPN-414): ${text}`);
});

stub("the release run is started for tag `v1.4.0`", "^the release run is started for tag `v1\\.4\\.0`$");
stub("it checks out and prepares exactly that tag", "^it checks out and prepares exactly that tag$");
stub("the release run is started for tag `release-1.4`", "^the release run is started for tag `release-1\\.4`$");
stub("it refuses the tag and builds nothing", "^it refuses the tag and builds nothing$");
stub("a release tag points to a commit that is not on the default branch", "^a release tag points to a commit that is not on the default branch$");
stub("the release run fails before building", "^the release run fails before building$");
stub("the release run is started for tag `v1.4.0` and `pubspec.yaml` says 1.4.0", "^the release run is started for tag `v1\\.4\\.0` and `pubspec\\.yaml` says 1\\.4\\.0$");
stub("the version check passes", "^the version check passes$");
stub("the tag says 1.4.0 and `pubspec.yaml` says 1.3.9", "^the tag says 1\\.4\\.0 and `pubspec\\.yaml` says 1\\.3\\.9$");
stub("the release run fails with a message naming both values and builds nothing", "^the release run fails with a message naming both values and builds nothing$");
stub("every gate passes", "^every gate passes$");
stub("the release run proceeds to build artefacts", "^the release run proceeds to build artefacts$");
stub("one BDD scenario fails on the tagged commit", "^one BDD scenario fails on the tagged commit$");
stub("no artefact is published and the failing scenario is named in the summary", "^no artefact is published and the failing scenario is named in the summary$");
stub("a scenario of a released capability is marked work in progress", "^a scenario of a released capability is marked work in progress$");
stub("the release run fails", "^the release run fails$");
stub("commits include `feat:`, `fix:` and `chore:` messages", "^commits include `feat:`, `fix:` and `chore:` messages$");
stub("the notes list features and fixes in separate groups and omit chores", "^the notes list features and fixes in separate groups and omit chores$");
stub("a commit carries a `!` or a `BREAKING CHANGE:` footer", "^a commit carries a `!` or a `BREAKING CHANGE:` footer$");
stub("the notes list it under breaking changes and the release requires a minor bump while the major version is 0 and a major bump otherwise", "^the notes list it under breaking changes and the release requires a minor bump while the major version is 0 and a major bump otherwise$");
stub("a commit message since the last tag is not a Conventional Commit", "^a commit message since the last tag is not a Conventional Commit$");
stub("the changelog step fails naming the commit", "^the changelog step fails naming the commit$");
stub("the build steps finish", "^the build steps finish$");
stub("the release run holds store and open artefacts for both platforms", "^the release run holds store and open artefacts for both platforms$");
stub("the publish step runs", "^the publish step runs$");
stub("only open-flavour files are attached to the public release", "^only open-flavour files are attached to the public release$");
stub("the iOS build fails", "^the iOS build fails$");
stub("nothing is published, including the Android assets", "^nothing is published, including the Android assets$");
stub("a release build starts with a tool whose version differs from the repository's pin files", "^a release build starts with a tool whose version differs from the repository's pin files$");
stub("the build stops and names the tool, its version and the pinned version", "^the build stops and names the tool, its version and the pinned version$");
stub("a release step invokes `docker`", "^a release step invokes `docker`$");
stub("the docker guard test fails", "^the docker guard test fails$");
stub("the file is read", "^the file is read$");
stub("every public asset appears once with its hash", "^every public asset appears once with its hash$");
stub("a downloaded asset's hash differs from the file", "^a downloaded asset's hash differs from the file$");
stub("the publish run fails and the release stays unpublished", "^the publish run fails and the release stays unpublished$");
stub("the provenance file is read", "^the provenance file is read$");
stub("it names the tagged commit, the run and each asset hash", "^it names the tagged commit, the run and each asset hash$");
stub("a user verifies the signature with the published public key", "^a user verifies the signature with the published public key$");
stub("verification succeeds", "^verification succeeds$");
stub("`SHA256SUMS` is edited after signing", "^`SHA256SUMS` is edited after signing$");
stub("signature verification fails", "^signature verification fails$");
stub("a release runs", "^a release runs$");
stub("every asset is listed in `SHA256SUMS`, the checksums and provenance are signed with the release key, no hosted attestation is published, and the release notes state how to verify the signatures", "^every asset is listed in `SHA256SUMS`, the checksums and provenance are signed with the release key, no hosted attestation is published, and the release notes state how to verify the signatures$");
stub("the attestation hook returns no records", "^the attestation hook returns no records$");
stub("the release publishes unchanged, with the same asset list and checksums as before the call", "^the release publishes unchanged, with the same asset list and checksums as before the call$");
stub("the attestation hook throws for an asset", "^the attestation hook throws for an asset$");
stub("nothing is published and the failure names the asset", "^nothing is published and the failure names the asset$");
stub("the builds and checks succeed", "^the builds and checks succeed$");
stub("the release run ends with a plan summary and publishes nothing", "^the release run ends with a plan summary and publishes nothing$");
stub("the owner never starts the publish run", "^the owner never starts the publish run$");
stub("nothing is published", "^nothing is published$");
stub("an account other than the owner's starts the publish run", "^an account other than the owner's starts the publish run$");
stub("the run fails before reading any secret", "^the run fails before reading any secret$");
stub("the release run finishes", "^the release run finishes$");
stub("the summary lists version, asset names, hashes of the unsigned build outputs and the changelog, and says the final checksums are computed after signing", "^the summary lists version, asset names, hashes of the unsigned build outputs and the changelog, and says the final checksums are computed after signing$");
stub("a build step runs in the release run", "^a build step runs in the release run$");
stub("it cannot read the signing key or the token", "^it cannot read the signing key or the token$");
stub("the token is used on the code repository", "^the token is used on the code repository$");
stub("the request is refused", "^the request is refused$");
stub("the logs of a release and a publish run are scanned", "^the logs of a release and a publish run are scanned$");
stub("no secret value appears", "^no secret value appears$");
stub("every step succeeds", "^every step succeeds$");
stub("the release is public with all assets and the source lists the new version", "^the release is public with all assets and the source lists the new version$");
stub("one asset upload fails", "^one asset upload fails$");
stub("the draft is deleted and neither release nor source changes", "^the draft is deleted and neither release nor source changes$");
stub("the source commit fails after the release is published", "^the source commit fails after the release is published$");
stub("the release is returned to draft and the source is left unchanged", "^the release is returned to draft and the source is left unchanged$");
stub("the owner withdraws version 1.4.0", "^the owner withdraws version 1\\.4\\.0$");
stub("the repository's latest release is 1.3.2 and the source's newest entry is 1.3.2", "^the repository's latest release is 1\\.3\\.2 and the source's newest entry is 1\\.3\\.2$");
stub("the owner withdraws the only published release", "^the owner withdraws the only published release$");
stub("the repository has no latest release, the source lists no versions and the app announces nothing", "^the repository has no latest release, the source lists no versions and the app announces nothing$");
stub("withdrawal runs twice", "^withdrawal runs twice$");
stub("the second run changes nothing and reports success", "^the second run changes nothing and reports success$");
stub("the app checks after withdrawal", "^the app checks after withdrawal$");
stub("it does not announce version 1.4.0", "^it does not announce version 1\\.4\\.0$");
stub("a dry run completes", "^a dry run completes$");
stub("the releases repository is unchanged and the summary lists the planned assets", "^the releases repository is unchanged and the summary lists the planned assets$");
stub("the documented dry-run commands are executed", "^the documented dry-run commands are executed$");
stub("they succeed", "^they succeed$");
stub("the document is read", "^the document is read$");
stub("it explains what loss of the signing key means for existing installs and what to do", "^it explains what loss of the signing key means for existing installs and what to do$");
