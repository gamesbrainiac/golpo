# Project Gutenberg access policy review (task TXT-412)

This is an engineering review written for the app owner to decide on. It is NOT legal advice and
makes no legal conclusion. It quotes Project Gutenberg's own pages as they were read on
2026-12-10; the pages carry no revision date, so they may change at any time. The text was
extracted from the fetched pages by an automatic fetch tool that summarises pages, so each quote
should be re-checked against the live URL by the owner before signing.

No Gutenberg plugin code exists yet. Nothing here lets the plugin ship: the release gate at the
end of this file (see "Owner sign-off") must be filled in by the owner first.

## 1. Summary and recommendation

- Gutenberg says its website "is intended for human users only" and that perceived automated use
  "will result in a temporary or permanent block". It carves out exceptions: its harvest URL, its
  mirrors, its catalogue files and the OPDS feed under conditions.
- The OPDS feed (the plan in design D13) is allowed for applications only if they follow rules:
  a user-agent with a contact address, no more requests than a person with a browser, one page of
  results per search, and high-volume apps should host their own feed from the catalogue database.
- `robots.txt` contains `Disallow: /ebooks/search`. As a plain prefix rule this also matches
  `/ebooks/search.opds/`, the feed the design plans to query. This conflicts with the terms page
  that invites OPDS apps, and only Gutenberg can say which one wins.
- Gutenberg "expect[s] to sunset the existing XML-based OPDS feeds in 2027". A plugin built on the
  XML feed would have a short life.
- Catalogue metadata is offered as files ("granted to the public domain"): `pg_catalog.csv`
  (weekly) and RDF (daily).

RECOMMENDATION (awaiting the owner's decision): choose the signed catalogue snapshot design for
search (decision `snapshot`), built weekly in CI from `pg_catalog.csv` and searched locally in the
plugin. Use Gutenberg's file URLs directly only for the single file a user chooses to download, and
ask Gutenberg in writing (open question 1) to confirm that app downloads from `www.gutenberg.org`
are acceptable. Do not ship the direct OPDS design. Reasons are in section 5.

## 2. Sources

All fetched with plain GET requests by the fetch tool (generic client identity, no personal
information), spaced apart. "Retrieved" is UTC.

| URL | Retrieved | Status |
| --- | --- | --- |
| https://www.gutenberg.org/policy/robot_access.html | 2026-12-10 21:58Z | retrieved |
| https://www.gutenberg.org/robots.txt | 2026-12-10 21:59Z | retrieved |
| https://www.gutenberg.org/policy/terms_of_use.html | 2026-12-10 22:00Z | retrieved (read twice; the second read may have come from the tool's cache) |
| https://www.gutenberg.org/ebooks/offline_catalogs.html | 2026-12-10 22:01Z | retrieved (read twice; the second read, for the OPDS sunset, may have come from the tool's cache) |
| https://www.gutenberg.org/help/mirroring.html | 2026-12-10 22:02Z | retrieved |
| https://www.gutenberg.org/policy/permission.html | 2026-12-10 22:03Z | retrieved |
| Any page about an API for apps, a list of HTTP mirror hosts, the hosts that serve files and download rules for apps | not retrieved | not fetched (no such page was found among those read; request budget). Everything that depends on them is UNVERIFIED |

Six distinct pages, eight tool calls at most, all to `www.gutenberg.org`.

## 3. Findings (what the sources say, then what it means)

### 3.1 Automated access to the website
Source (robot_access.html, verified): "The Project Gutenberg website is intended for human users
only." and "Any perceived use of automated tools to access the Project Gutenberg website will
result in a temporary or permanent block". The terms page repeats that the site "is intended for
human users only" and that a block is of the IP address.
Meaning: a plugin that fetches search result pages like a scraper is exactly what is forbidden.
Blocks are per IP, so in a direct design it is the end user who gets blocked.

### 3.2 What robots should use instead
Source (robot_access.html, verified): "The best way to have a local up-to-date copy of all files is
to setup a private mirror"; selected files can be harvested with a wget URL
(`https://www.gutenberg.org/robot/harvest?filetypes[]=html`, the example uses `wget -w 2`);
"The catalog data are granted to the public domain."
Meaning: bulk or repeated access should go through a mirror, the harvest URL or the catalogue
files, not the website. The harvest URL is for copying many files and does not fit an app fetching
one book.

### 3.3 robots.txt (verified)
Complete content as read: `User-agent: *` and `Disallow: /ebooks/search`.
Meaning (interpretation): the rule is a path prefix, so `/ebooks/search.opds/` is covered. A
robots-respecting client would not fetch the planned OPDS start URL. Gutenberg's terms page
separately invites OPDS apps, so the two statements seem to disagree. UNVERIFIED which one
Gutenberg intends; ask them (open question 1).

### 3.4 OPDS rules for applications
Source (terms_of_use.html, verified): "Every application that uses our OPDS feed must:" use "a
proper user-agent, like: calibre/1.1.0 (+http://www.calibre.org)"; "Always include a contact
address like a web page or email, so we can reach you."; "Applications without contact address
and application developers that do not respond to our inquiries will be blocked"; "Make no more
requests to our servers than a user with a browser typically would make (eg. for every search,
request only one page of results, and automatically request the next page only if the users
scrolls to the bottom of the previous page)."; "If your application makes lots of requests, your
users will be blocked at the IP level."; "For high-volume OPDS applications consider downloading
our catalog database and hosting your own OPDS feed."; "If you have special needs, contact us,
don't try to `hack around`."
Meaning: the OPDS feed is offered to reading apps, with strict rules. The design's cap of 2
requests per call and its "Golpo" user-agent are not enough: the user-agent needs a contact URL or
email (an owner decision), and a search must be one request. No number of requests per minute is
stated; "no more than a person with a browser" is the only limit, so the plugin's own limits below
are our conservative reading, not a published figure.

### 3.5 OPDS future
Source (offline_catalogs.html, verified): "To use Project Gutenberg's OPDS feed, start at
https://www.gutenberg.org/ebooks/search.opds/"; "We expect to sunset the existing XML-based OPDS
feeds in 2027."; a JSON OPDS2 feed "is currently available for testing. Please contact us for
details and access."
Meaning: today is 2026-12-10, so the XML feed may disappear within about a year. The replacement
is not public.

### 3.6 Catalogue files
Source (offline_catalogs.html, verified): CSV at `/cache/epub/feeds/pg_catalog.csv`, "updated once
a week"; RDF "updated daily"; MARC "regenerated weekly on Sundays". Catalogue data is public domain
(3.2).
Meaning: a snapshot built from the CSV is at most about a week old. Fetching the CSV in CI is one
request a week; this is bulk catalogue use that the pages invite. Whether a CI job may fetch the
file over HTTP rather than rsync is UNVERIFIED (the mirroring page recommends rsync for copies of
the collection).

### 3.7 Mirrors and file hosting
Source (mirroring.html, verified): "we ask you use rsync to create and update your copy from us";
"The wget and cURL tools are not suitable."; rsync sources `rsync.ibiblio.org::gutenberg` and
`gutenberg.pglaf.org::gutenberg`; "The ibiblio site is the main home of Project Gutenberg, but it
is not the only server."
Meaning: these are rsync sources for mirror operators, not download hosts for apps. UNVERIFIED:
which host serves files to apps, whether apps may link to or download from `www.gutenberg.org`
file URLs (`/cache/epub/<id>/` and `/ebooks/<id>.<fmt>`), whether there is a list of HTTP mirrors
an app may use, and whether files are redirected to another host. The pages read do not say. The
manifest allowlist (`gutenberg.org`, `www.gutenberg.org`) is only correct if files stay on those
hosts; check by one manual download before TXT-405.

### 3.8 Trademark, licence and attribution
Source (permission.html, verified): "The name "Project Gutenberg" is a registered trademark.";
"No permission is needed for non-commercial use."; for commercial use "you need to pay royalties
for any commercial use", proportional when the use is minor; you "can freely redistribute any
eBook, anywhere, any time, with or without the "Project Gutenberg" trademark included."
Source (terms_of_use.html, verified): "Non-US persons are advised to check copyright laws of their
country before accessing any eBooks."; Gutenberg "offers no warranty or assurances about copyright
status"; "We will not tolerate mock Gutenberg front-ends that pocket advertising revenues while
leaving the cost of actually serving the files to us."
Meaning: the plugin name "Project Gutenberg" describes the source. Whether Golpo counts as
commercial, and whether naming a plugin after the mark needs a licence, is the owner's call
(open question 3). The pages read do not ask for attribution; the plugin should still say where
books come from. Nothing read says the licence text in each ebook must be kept; it is shipped
inside the ebook files and the app does not alter files. The app should state that titles offered
are public domain in the United States only, and that users elsewhere must check their local law
(the manifest description already plans the first part). The app must not show advertising next to
Gutenberg content that depends on Gutenberg serving files (mock front-end rule); Golpo shows none
today.

## 4. Endpoints and request volumes

Spacing and caching rules in both designs: an identifying User-Agent with a contact URL; at least
2 seconds between any two requests to Gutenberg hosts (our choice; the only figure in the sources
is the `-w 2` of the wget example); results cached for an hour; no automatic retry; on 403 or 429
stop all requests to that host for the `Retry-After` period, or 1 hour if absent (matches the
provisional contract's 3600 seconds); never fetch next pages automatically.

### Direct design (OPDS)
| Action | Requests | Endpoint |
| --- | --- | --- |
| Search | 1 per submitted search (one page of 25); 1 more only when the user scrolls to the end | `https://www.gutenberg.org/ebooks/search.opds/?query=...` (conflicts with robots.txt, see 3.3) |
| Choose download | 1 to read the ebook's format list (an `www.gutenberg.org/ebooks/<id>.opds` style entry, not verified to exist), then the file itself | `https://www.gutenberg.org/cache/epub/<id>/...` or `https://www.gutenberg.org/ebooks/<id>.<format>` |

This stays within "what a browser user does" only if searches are submitted, not issued per
keystroke.

### Snapshot design
| Action | Requests to Gutenberg | Requests elsewhere |
| --- | --- | --- |
| Search | 0 | 0 per search; the snapshot (compressed, estimated a few MB, not measured) is fetched or bundled about once per week |
| Choose download | 0 to resolve (ids and formats come from the snapshot); the file itself is 1 request to a `www.gutenberg.org` file URL (UNVERIFIED permitted, see 3.7) | none |
| CI, weekly | 1 request for `pg_catalog.csv` (or rsync) | publishes the signed snapshot to hosting we control |

## 5. The two designs compared

| | Direct (OPDS) | Signed snapshot |
| --- | --- | --- |
| Compliance risk | High: robots.txt conflict, one page per search, contact in user-agent, users blocked at IP level on misbehaviour | Low for search; the file download remains a direct request, one per user action |
| Freshness | Live | up to about a week old (CSV weekly); new releases appear next week |
| Engineering cost | Lowest: tolerant XML reader | Higher: CI job building a slim index, signature verification and local search in the plugin, snapshot delivery |
| Operational cost | none | static hosting we own, a signing key, a weekly job to watch |
| Who hosts and signs | n/a | the owner: hosting and the first-party release key (the key stays owner-held) |
| Failure modes | feed sunset in 2027, blocks, markup changes | CI stale (plugin shows its age), key rotation, Gutenberg changes the CSV columns |
| Privacy | Gutenberg sees the user's IP, search words and timing | the snapshot host sees only a weekly fetch (IP, no search terms); Gutenberg sees only downloads the user chose |

RECOMMENDATION (not a decision; the owner decides): snapshot for search. It avoids the robots.txt
conflict, the per-user IP block risk, the 2027 sunset and leaking search words, at the price of a
weekly CI job and hosting. Keep downloads direct but one at a time, and get Gutenberg's answer on
hot-linking first. Design D13 already names this as the fallback; only the plugin's `src/` and
manifest domains change.

## 6. Open questions for the owner
1. Will the owner write to Project Gutenberg (contact address on their site) asking: may a free
   reading app fetch single files from `www.gutenberg.org`; does `Disallow: /ebooks/search` apply
   to the OPDS feed; may CI fetch `pg_catalog.csv` once a week? A written answer should be
   linked here.
2. What contact web page or email goes into the User-Agent? (Not a personal address.)
3. Is Golpo commercial for the trademark rules (royalties), and may the plugin be named "Project
   Gutenberg"?
4. Who hosts and signs the snapshot (owner's key, static hosting)?
5. Is a snapshot up to a week old acceptable?

Engineering items, not for the owner: whether `host.fetch` lets a plugin set the User-Agent, and
whether the manifest needs the snapshot domain added (to be checked in TXT-405).

## 7. Impact on the provisional contract
- `tools/test/support/gutenberg.js` assumes OPDS search at `www.gutenberg.org/ebooks/search.opds/`
  and hosts `gutenberg.org`, `www.gutenberg.org`. If the owner picks `snapshot`, the search
  endpoint in that file, the "Only declared endpoints" scenario and the plugin-gutenberg spec's
  catalogue wording change, and the manifest allowlist gains the snapshot host. If `direct` is
  picked, the user-agent contact, one request per search and the robots.txt question must be
  settled first.
- The spec's cap of 2 requests per call is within the rules only if a search uses 1.

## 8. Re-review rule
Re-read the sources and update this file: before every release that includes the plugin, whenever
OPDS is sunset or the feed address changes, and at least every 180 days. The release gate rejects a
sign-off dated more than 180 days ago, so a stale decision blocks bundling until the owner reviews
and signs again.

## Owner sign-off
Only the owner fills in the three lines below, by hand. Nobody else, and no tool or agent, may
sign. Allowed decisions: `direct` or `snapshot` (see sections 1 and 5). The date is an ISO date
(`YYYY-MM-DD`), not in the future and not older than 180 days.
`tools/guardrails/gutenberg-policy-signoff.sh` checks these lines, and `make bundle-plugins`
refuses to bundle while they are empty or invalid.

Decision: snapshot
Signed-off-by: Nafiul Islam
Date: 2026-12-16
