# Public Suffix List snapshot

`public_suffix_list.g.dart` contains the rules of the
[Public Suffix List](https://publicsuffix.org/), maintained by the Mozilla
Foundation and its contributors, downloaded from
<https://publicsuffix.org/list/public_suffix_list.dat>. The date and SHA-256 of
the snapshot are recorded at the top of the generated file.

The Public Suffix List is subject to the terms of the Mozilla Public License,
v. 2.0. If a copy of the MPL was not distributed with this file, you can obtain
one at <https://mozilla.org/MPL/2.0/>. The generated file is a modified form of
the list (comments removed, internationalised rules converted to A-labels,
rules grouped by top-level label) and remains under the MPL 2.0; the rest of
golpo_core is not affected by it.

## Updating

Run `tools/psl/update-psl.sh` from the repository root. It downloads the list
once, records the source URL, retrieval date and SHA-256, and regenerates the
data file with `tools/psl/generate-psl.mjs`. It never runs in tests or builds.
Review the diff and run `cd packages/golpo_core && fvm dart test
test/plugins/` before committing.

The file name ends in `.g.dart` so the workspace's existing generated-code
exclusion in `analysis_options.yaml` (`**/*.g.dart`) keeps it out of analysis;
the generator emits already formatted code, so `make format` checks it like any
other file.
