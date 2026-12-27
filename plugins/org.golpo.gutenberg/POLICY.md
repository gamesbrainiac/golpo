# Project Gutenberg access policy review

For the owner of Golpo to read and decide on. This is not legal advice. It was rewritten on
2026-12-27 for the plugin as it is now. A signature or date from before that day belongs to the
earlier text, not to this one.

## 1. Summary and recommendation

- The plugin searches a copy of Project Gutenberg's catalogue that is inside the plugin. A search
  sends nothing to Project Gutenberg.
- It contacts Project Gutenberg only when a user chooses a text to download. That is one file from
  `www.gutenberg.org`, sent straight to the user's phone or tablet.
- With each download it says who is asking. Until now the address in that line was made up, so
  finished versions of the app leave the plugin out. The proposed address is Golpo's public GitHub
  page: `https://github.com/gamesbrainiac/golpo`. It is never an email address.
- The main doubt: Project Gutenberg says its website is for people, not for automated tools, and
  its pages do not say whether an app may fetch one book when a person asks for it (section 3).

**Recommendation:** keep the design with the catalogue inside the plugin (called `snapshot` below),
accept the GitHub page as the contact, and make sure somebody reads and answers what is posted
there. The other design, searching their website live (called `direct`), is not recommended; see
section 5.

## 2. Sources

| Page | Last read | How |
| --- | --- | --- |
| https://www.gutenberg.org/policy/robot_access.html | 2026-12-27 | from a saved copy of the whole page |
| https://www.gutenberg.org/robots.txt | 2026-12-27 | from a saved copy of the whole file |
| https://www.gutenberg.org/policy/terms_of_use.html | 2026-12-10 | through a tool that summarises pages |
| https://www.gutenberg.org/policy/permission.html | 2026-12-10 | through a tool that summarises pages |

The last two were **not** read again for this version. Their quotes may be out of date or not word
for word. Please open both pages in a browser and compare them with the quotes in section 3.

All four were fetched by a program and not by a person in a browser, which their own rule in 3.1
speaks against. No program should fetch these pages again; a person should open them.

## 3. What Project Gutenberg says

### 3.1 Automated tools

- "The Project Gutenberg website is intended for human users only." (robot_access.html, read
  2026-12-27)
- "Any perceived use of automated tools to access the Project Gutenberg website will result in a
  temporary or permanent block of your IP address. The only exceptions to this rule are below."
  (robot_access.html, read 2026-12-27)
- `Disallow: /ebooks/search` (robots.txt, read 2026-12-27; it is the only thing the file forbids)

The exceptions on that page are for copying many files and for the catalogue. An app that fetches
one book because a person tapped on it is not mentioned, neither allowed nor forbidden. If Project
Gutenberg sees it as an automated tool, the user's own internet address is what gets blocked. The
plugin does not use the search pages that robots.txt forbids.

### 3.2 The catalogue

- "The catalog data are granted to the public domain." (robot_access.html, read 2026-12-27)

So the plugin may carry a copy of it.

### 3.3 Rules for apps

These rules are written for apps that use Project Gutenberg's own search feed (OPDS). The plugin
does not use that feed, but no closer rules for apps were found, so it is measured against them.

- "Always include a contact address like a web page or email, so we can reach you."
  (terms_of_use.html, read 2026-12-10)
- "Applications without contact address and application developers that do not respond to our
  inquiries will be blocked" (terms_of_use.html, read 2026-12-10)
- "Make no more requests to our servers than a user with a browser typically would make"
  (terms_of_use.html, read 2026-12-10)
- "We will not tolerate mock Gutenberg front-ends that pocket advertising revenues while leaving
  the cost of actually serving the files to us." (terms_of_use.html, read 2026-12-10)

A web page is accepted as a contact. But somebody has to answer: a question from Project Gutenberg
would arrive as a public issue on the GitHub page. The plugin adds no advertising.

### 3.4 The name, and copyright

- "The name "Project Gutenberg" is a registered trademark." (permission.html, read 2026-12-10)
- "No permission is needed for non-commercial use." (permission.html, read 2026-12-10)
- "you need to pay royalties for any commercial use" (permission.html, read 2026-12-10)
- "Non-US persons are advised to check copyright laws of their country before accessing any
  eBooks." (terms_of_use.html, read 2026-12-10)

The plugin is called "Project Gutenberg" because the books come from there. Its icon is our own
drawing, not their logo. Its description says that the books are in the public domain in the United
States; it does not say that this may differ in other countries.

## 4. What the plugin does

| When | What goes to Project Gutenberg |
| --- | --- |
| Installing, opening or searching | Nothing |
| The user chooses a text, or taps to download it again | A request for that one file |

- **No crawling.** The plugin does not read their web pages, follow links or fetch anything ahead
  of time.
- **A frozen catalogue.** It was downloaded once, on 2026-12-16, and is never refreshed. It holds
  28,992 of the 79,769 entries. Newer books are missing.
- **One file for each choice.** If a user chooses several texts, the app downloads at most two at
  the same time and the others wait.
- **Trying again.** If the connection breaks or the server is busy, the app tries again by itself,
  at most five times in a row without progress, after 2, 4, 8, 16 and 32 seconds. If the server
  asks for a longer wait, the app waits up to five minutes; if it asks for more, the app gives up.
  If the server refuses the download, the app may ask once more and then stops.
- **One host.** The only host the plugin may use is `www.gutenberg.org`. The address of a file
  starts with `https://www.gutenberg.org/ebooks/` and their server passes it on to another address
  on the same host (checked for two books on 2026-12-16, see `FILE-HOSTS.md`).
- **What it says about itself** (the "User-Agent"). Today, with the made-up address:
  `Golpo/0.1.0 (plugin org.golpo.gutenberg; +https://contact.invalid/golpo-gutenberg-demo)`.
  After the change:
  `Golpo/0.2.0 (plugin org.golpo.gutenberg; +https://github.com/gamesbrainiac/golpo)`.
- **What they can see.** The user's internet address, the file, the time and that line. The app
  does not send what the user searched for.
- **The file stays as it is.** The app keeps the downloaded file unchanged, with the licence text
  that Project Gutenberg puts in it.

## 5. The two designs compared

| | `snapshot`: catalogue inside the plugin (built) | `direct`: search their website live (not built) |
| --- | --- | --- |
| Their rules | Searches do not touch their website. Downloads remain the open point of 3.1 | Uses addresses that robots.txt forbids |
| New books | Missing until we make a new catalogue | Found at once |
| Privacy | They see only downloads | They see every search |
| If they change their website | Search keeps working; downloads may fail | Search and downloads may fail |

**Recommendation:** `snapshot`.

## 6. Questions for the owner

Already decided by you: the catalogue is frozen and comes with the plugin (2026-12-16), and the
contact is the GitHub page, never an email address (2026-12-27).

Still open:

1. **Who reads the GitHub page?** An unanswered question can get the app blocked (3.3). By naming
   the page you accept that somebody looks at new issues there regularly.
2. **Is the name all right?** "Project Gutenberg" is their trademark. Their page asks for no
   permission for non-commercial use. If Golpo ever earns money, look at this again first.
3. **Do you want to ask them first?** As far as this project's notes show, nobody has asked Project
   Gutenberg whether an app may fetch single files from `www.gutenberg.org` when a person asks for
   a book. A written yes would settle the main doubt of section 1. Asking is recommended; nothing
   in the app waits for it.

## 7. What happens after your decision

- **If you agree**, you add one line with the contact and a new date at the end of this file.
  Then the made-up address in the plugin is replaced and the plugin becomes version 0.2.0. Finished
  versions of the app can offer it once Golpo's own plugins are signed with your key.
- **If you do not agree**, leave the end of this file as it is. Finished versions of the app then
  go on without the plugin.
- A check compares the address in the plugin with the one you wrote. If they differ, or if the
  address is an email address, the plugin is not packed.

## 8. When to read this again

Read the four pages of section 2 again, in a browser, and update this file:

- before each release that contains the plugin;
- when the plugin's catalogue, contact, hosts or way of downloading changes;
- when Project Gutenberg writes to us or blocks a download;
- at least every 180 days. A check refuses a date older than that, and the plugin is then left out.

## Owner sign-off
Only the owner fills in the three lines below, by hand. Nobody else, and no tool or agent, may
sign. Allowed decisions: `direct` or `snapshot` (see sections 1 and 5). The date is an ISO date
(`YYYY-MM-DD`), not in the future and not older than 180 days.
`tools/guardrails/gutenberg-policy-signoff.sh` checks these lines, and `make bundle-plugins`
refuses to bundle while they are empty or invalid.

Decision: snapshot
Signed-off-by: Nafiul Islam
Date: 2026-12-16
