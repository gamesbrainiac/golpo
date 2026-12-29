# Design

## Sources compared (2026-12-29)

| Source | Finding |
| --- | --- |
| Libro.fm | 403 for every automated request, also for `robots.txt` and the terms. No public API found. Dropped by the owner. |
| Hardcover | Official GraphQL API at `api.hardcover.app`, in beta. Editions have `audio_seconds`, `isbn_13`, `asin`, publisher, language, release date, image and contributors with roles; books have description and series with a number. Phone apps are supported through OAuth with PKCE. Free accounts: 60 requests a minute, 5,000 a day. Its docs claim no rights in the book data; data of its users (reviews, ratings, lists) may not be used by public products. |
| Apple search API | No key. Author, cover, description, release date. No narrator, series or length in the answers. About 20 requests a minute; covers only to promote the content in the store. The fall-back. |
| Open Library | Built in already, open data. Few audiobook editions. Stays. |
| Audnexus | Audible data. Excluded. |

Read from Hardcover's documentation repository (MIT). Not tried with a real account yet: task 1.1 does that before anything depends on it.

## Decisions

- **D1 Order of trust.** The user's edit, then the file's tags, then a plugin. A lower source fills a gap and never replaces a higher one. Every field stores its origin, so a plugin's values can be removed again.
- **D2 The threshold stays.** Only a match at or above `metadataAutoApplyConfidence` fills by itself. Below it the user chooses in the existing candidate sheet. All fields of one book come from one candidate, except the cover, so that a narrator of one edition never stands beside the publisher of another.
- **D3 Length decides between editions.** The host compares the audio's length with `durationSeconds`. Within 2 % supports a match; more than 10 % apart keeps it from being applied by itself. The rule is the host's and the length is not sent to the plugin.
- **D4 The whole library** is looked up one book at a time, can be stopped, goes on after a restart, and waits as long as a source asks for. Nothing is looked up until the user starts it.
- **D5 What leaves the device**: title and first author, or the ISBN. Never file names, positions or the list of books as such. The screen says so before the first run.
- **D6 Hardcover plugin.** Capabilities `metadata` and `account`; hosts `api.hardcover.app`, its sign-in host and its image host; the narrowest read scope. No personal access token is ever asked for: Hardcover forbids it. At most 2 requests per lookup, answers kept 24 hours. Signed out, it answers `auth-required` and other sources go on.
- **D7 Images** on Hardcover are uploaded by its users. The plugin offers a cover only as a candidate's cover; it is stored on the listener's device and shown nowhere else.

## Risks

- Hardcover may not accept Golpo's callback address (a custom scheme). Then the device code flow is needed, which the plugin host does not have: stop and ask the owner.
- Narrators may be missing for many books. Task 1.1 measures it on 30 public-domain and well-known titles; below 60 % with a narrator the owner decides again.
- The API is in beta and may change. The plugin fails softly, and the rest of this change does not depend on it.
