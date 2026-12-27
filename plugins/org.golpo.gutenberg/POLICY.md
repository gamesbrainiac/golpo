# Project Gutenberg access policy review

**Decided on 2026-12-27: finished versions of Golpo do not offer this plugin, for good.** Nothing in this file has to be
signed, and nobody writes to Project Gutenberg. The plugin stays in the repository, and in development builds, as an
example. This page keeps why, in short. It is not legal advice.

## 1. Summary

- Project Gutenberg says that its website is for people, not for automated tools. Its pages do not say whether an app may
  fetch one book when a person taps on it.
- The owner chose to leave the plugin out rather than to ask or to rely on a reading of those pages.
- A fixed rule in the code keeps it out, whatever this file, the contact or a signing key says. See "Never in a finished
  version" in [README.md](README.md).

## 2. Sources

| Page | Last read | How |
| --- | --- | --- |
| https://www.gutenberg.org/policy/robot_access.html | 2026-12-27 | from a saved copy of the whole page |
| https://www.gutenberg.org/robots.txt | 2026-12-27 | from a saved copy of the whole file |

No program should fetch these pages again; a person can open them in a browser.

## 3. What Project Gutenberg says

- "The Project Gutenberg website is intended for human users only." (robot_access.html, read 2026-12-27)
- "Any perceived use of automated tools to access the Project Gutenberg website will result in a temporary or permanent
  block of your IP address. The only exceptions to this rule are below." (robot_access.html, read 2026-12-27) The exceptions
  are for copying many files and for the catalogue.
- "The catalog data are granted to the public domain." (robot_access.html, read 2026-12-27) So the plugin may carry a copy.
- `Disallow: /ebooks/search` (robots.txt, read 2026-12-27)

## 4. What the plugin does in a development build

- Installing, opening and searching send nothing to Project Gutenberg. The catalogue is a frozen copy inside the plugin,
  downloaded once on 2026-12-16.
- Choosing a text sends a request for that one file to `www.gutenberg.org`, with a made-up contact address.

## 5. The two designs compared

The catalogue inside the plugin (`snapshot`) was built. Searching their website live (`direct`) was not: it would use
addresses that robots.txt forbids.

## 6. Questions for the owner

None.

## 7. What happens after your decision

Nothing more. The lines at the end of this file are history: no tool reads them any more. The check
`tools/guardrails/gutenberg-policy-signoff.sh` that they mention is gone, and so is the 180 day limit.

## 8. When to read this again

Only if the decision itself is ever taken up again. Then start with a new review: this one is not a basis for release.

## Owner sign-off
Only the owner fills in the three lines below, by hand. Nobody else, and no tool or agent, may
sign. Allowed decisions: `direct` or `snapshot` (see sections 1 and 5). The date is an ISO date
(`YYYY-MM-DD`), not in the future and not older than 180 days.
`tools/guardrails/gutenberg-policy-signoff.sh` checks these lines, and `make bundle-plugins`
refuses to bundle while they are empty or invalid.

Decision: snapshot
Signed-off-by: Nafiul Islam
Date: 2026-12-16
