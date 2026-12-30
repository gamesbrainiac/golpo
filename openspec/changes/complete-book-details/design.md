# Design

## Sources compared (2026-12-29)

| Source | Finding |
| --- | --- |
| Libro.fm | 403 for every automated request, also for `robots.txt` and the terms. No public API found. Dropped by the owner. |
| Hardcover | Official GraphQL API at `api.hardcover.app`, in beta. Editions have `audio_seconds`, `isbn_13`, `asin`, publisher, language, release date, image and contributors with roles; books have description and series with a number. Phone apps are supported through OAuth with PKCE. Free accounts: 60 requests a minute, 5,000 a day. Its docs claim no rights in the book data; data of its users (reviews, ratings, lists) may not be used by public products. |
| Apple search API | No key. Author, cover, description, release date. No narrator, series or length in the answers. About 20 requests a minute; covers only to promote the content in the store. Not needed now. |
| Open Library | Built in already, open data. Few audiobook editions. Stays. |
| Audnexus | **Chosen by the owner.** Open-source service at `api.audnex.us`, no key. `GET /books/search?q=<title author>&region=us` answers with up to 10 full records: narrators, series with position, length in minutes, ISBN (sometimes empty), publisher, language, release date, description, cover. 300 requests a minute per address (`x-ratelimit-*` headers, 429 beyond). The data comes from Audible's catalogue; covers are at `m.media-amazon.com`. Its makers call it the legacy service and point to AudiobookDB, which they curate. |

Read from Hardcover's documentation repository (MIT). Not tried with a real account.

Audnexus was tried on 2026-12-29 with ten well-known titles: ten found, all with narrator, length, description, publisher, date and cover, nine with an ISBN, six with a series. For Dracula the first hit was a new dramatisation of 357 minutes: the title alone does not find the edition, the length must.

## Decisions

- **D1 Order of trust.** The user's edit, then the file's tags, then a plugin. A lower source fills a gap and never replaces a higher one. Every field stores its origin, so a plugin's values can be removed again.
- **D2 The threshold stays.** Only a match at or above `metadataAutoApplyConfidence` fills by itself. Below it the user chooses in the existing candidate sheet. All fields of one book come from one candidate, except the cover, so that a narrator of one edition never stands beside the publisher of another.
- **D3 Length decides between editions.** The host compares the audio's length with `durationSeconds`. What belongs to one recording (narrators, publisher, release date, ISBN, language, cover) is filled without asking only when the lengths are at most 2 % apart. Otherwise, or when a source gives no length, the match is offered for the user to choose; a missing author and cover are still filled as before when the source has no lengths. The first of several hits counts for nothing: the one closest in length wins. The rule is the host's and the length is not sent to the plugin.
- **D4 The whole library** is looked up one book at a time, can be stopped, goes on after a restart, and waits as long as a source asks for. Nothing is looked up until the user starts it.
- **D5 What leaves the device**: title and author, and the ISBN when it is known (as built in MET-302; the screen says exactly this). Never file names, positions or the list of books as such. The screen says so before the first run.
- **D6 Audnexus plugin.** Capability `metadata` only; hosts `api.audnex.us` and `m.media-amazon.com`, nothing else. One request per lookup, two when the first finds nothing; answers kept 24 hours, as the service allows; at most 60 requests a minute, and it waits after a 429. The region is a setting with `us` as the default. Descriptions arrive as plain text or HTML and leave the plugin as plain text. Ratings, ASINs of authors and links to a shop are dropped.
- **D7 Texts and covers** belong to the publishers. They are stored on the listener's device and shown nowhere else; recorded answers in the repository carry invented descriptions and no pictures.
- **D8 Offered in the open edition only** (owner, 2026-12-30: "Have it in the Open Edition, but have an iOS open edition as well since we plan to put this on the AltStore"). Golpo Open offers the Audnexus plugin on Android and on iPhone, beside LibriVox and Open Library. The store edition, which AltStore PAL also gets, neither offers nor contains it, and a check on the built packages holds that; there it can still be installed from a file or link, as far as that edition allows plugins from outside. Like the others it is offered and not switched on by itself.
- **D9 When a plugin is removed** (owner, 2026-12-30: "Keep, offer to remove"), the details and covers it filled stay. When it filled any, the question before the removal has a switch, off by default: "Also remove the details it added to 40 books", with the real number. With the switch on they go after the plugin was removed, never when the removal failed; the user's own values and those from the files stay, and a field emptied this way counts as missing and not as cleared.

## Risks

- Audnexus is run by volunteers and called legacy by its makers: it may slow down, change or end. The plugin fails softly, and the rest of this change does not depend on it. AudiobookDB is the successor to look at.
- LibriVox recordings are mostly not in this catalogue. The length rule keeps a commercial narrator off a volunteer's recording.
- Amazon or a store reviewer may object to the data. Because the plugin is separate, it can be left out of a version without touching the rest.
