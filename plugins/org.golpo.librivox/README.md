# LibriVox plugin (`org.golpo.librivox`)

The first-party reference plugin for LibriVox, a catalogue of free public-domain audiobooks. It declares
the `search` and `source` capabilities and has no account. Version 0.2.0 (API 1.1) adds an optional download
route through a debrid provider (TorBox or Premiumize). Without a key, nothing changes: downloads come from
archive.org as before.

## Download route and keys (version 0.2.0, archive check 0.2.1, failure detail lines 0.2.2, unfinished recordings 0.2.3, preparing detail 0.2.4, no progress figure before the files are fetched 0.2.5, search by part of a title and "Almost ready" 0.2.6, "Almost ready" after any earlier figure 0.2.7, download links on any public server 0.2.8, a fetch that stops part way 0.2.9, the format tag of a search result 0.2.10)

Three settings, shown on the plugin's detail screen:

- **Download from** (`downloadRoute`): "LibriVox (archive.org)" (`direct`, the default), "TorBox" or "Premiumize".
  It is read at every download, so a change applies to the next one.
- **TorBox API key** (`torboxApiKey`) and **Premiumize API key** (`premiumizeApiKey`): secret settings. The app
  keeps them in the device's secure key store (the same store as content keys), never in the plugin's settings
  table, a backup, a log export or the plugin's own storage. The screen shows only "Set" or "Not set", and the
  field is empty when reopened. Only the key of the chosen route is read.

How a provider download works (`src/download.ts`, `src/debrid/route.ts`):

- The plugin picks the files the direct route would pick, takes the item's `.torrent` from archive.org, and asks the
  provider to fetch it (or reuses a copy the account already holds, or the provider's cache). The provider fetches
  the whole item, not only the chosen files.
- A copy that is not ready is not an error: the plugin answers "rate-limited, ask again in 30 seconds" and the app
  shows **Preparing download**. The app asks again until 30 minutes have passed, then shows "This is taking longer
  than usual" with "Try again" (the provider keeps working, so a later try often finds it ready). The plugin keeps
  the provider's transfer id in its storage, so a new tap continues instead of adding a second copy. A transfer with
  no progress for 10 minutes is dropped and reported as failed.
- **What the listener sees while a provider prepares a book.** The download is listed in Downloads as "Preparing
  download" at once, and stays there when the book screen is closed or the app is restarted. A line says where it was
  sent and how far it is: "Sent to TorBox. Preparing: 42%" (or "Sent to Premiumize. Waiting in its queue.", "Waiting for
  it to prepare the files." or "Almost ready."), with a progress bar and "Waiting 3 min". The plugin sends only the
  provider's name (the label of the "Download from" option), the provider's own fraction and a stage (`queued`,
  `fetching`, `finalising`); never a message, a link, an id, a time estimate or a key. Cancel removes the entry and
  leaves the provider's copy in the listener's account. No notification names or counts a preparing download. The app
  polls only while it runs; when it is closed the provider keeps preparing and the app asks again when it opens.
- **"Almost ready" (0.2.6; after any earlier figure since 0.2.7).** Once a transfer has shown a fetch figure above 0 (Premiumize's message names peers; TorBox's
  state is `downloading`), or the provider says it is copying the files (Premiumize "File n of m uploaded", TorBox
  `uploading`), every later answer without a fetch figure carries the stage `finalising`, so the row reads "Sent to
  {provider}. Almost ready." and not "Waiting for it to prepare the files". Any one figure is enough: the app asks only
  about every 30 seconds and may never see 99% (tablet, 2026-12-26: it saw 31% and 89%, then an answer without a figure for
  the last minute). A figure of exactly 0 is no sign, a figure that comes later is shown as it is (even 0), and the
  provider's own `queued` stays "Waiting in its queue". Never a figure above 0: "Waiting for it to prepare the files" stays,
  which is honest. Recorded twice on the tablet: Premiumize ran from-peer figures to 99.8% or 100%, then spent 45 to 50
  seconds on a second step before `finished`; the text of that step was not recorded. The plugin remembers the sign in its
  own storage, in the record that already holds the provider's transfer id (`reached`, the time of the last sign; nothing
  else is added; an older `reached: true` reads as a sign seen), so it survives an app restart. The app cannot do this alone:
  the entry keeps the last answer, not the highest figure, and a schema change is not allowed. If the write fails the answer
  is still right and a warning is logged; the next sign tries again, and until then the row may say "Waiting" again.
  **Time limit.** "Almost ready" lasts 30 minutes from the last sign (the app's own limit for one preparation,
  `downloadPrepareCap`); every new sign starts the 30 minutes again. After that the plugin gives the transfer up like a
  stalled one: it logs a line, forgets the record and fails with "<provider> could not fetch this recording" (the app shows
  its normal failure and a new tap starts over), so a dead transfer is not hidden behind "Almost ready". A transfer that
  showed a sign is never called stalled by the 10 minute rule.
- **A fetch that stops part way (0.2.9).** TorBox can fetch most of a book and then find nobody who shares the rest: its
  state is then `stalled (no seeds)` (tablet, 2026-12-27: 5% to 93% in 6.5 minutes, then no change). That is not a place in
  a queue. The plugin sends the stage `queued` together with the figure, and the row reads "Sent to TorBox. Stopped at
  93%: nobody is sharing the rest of the files right now." After 5 minutes with the same percent the row also says that the
  listener can keep waiting, cancel, or change where LibriVox downloads from, and shows "Plugin settings". Nothing is
  switched by itself. When the listener changes "Download from" to "LibriVox (archive.org)", the next check (about 30
  seconds later) downloads the book from archive.org in the same row. The plugin does not give a stopped transfer up,
  because it goes on when somebody shares the rest; the app's 30 minutes end the wait with "This is taking longer than
  usual". An app older than this version shows "Preparing: 93%". `stalled` at 0% stays "Waiting in its queue" and is
  dropped after 10 minutes, as before.
  **Premiumize has no such state.** Its public API names `queued`, `running`, `finished`, `seeding` and `error` and says
  nothing about missing peers. A transfer without sources stays `running`, so its last figure stays on the row. "From 0
  peer" in its message is no sign of it: the recorded healthy transfers say that at full speed. The sentence after 5
  minutes without a change covers this case.
- **No fallback to archive.org.** A provider route never returns an archive.org file link. A missing or rejected key,
  a full plan, a failed transfer or an offline provider is an error the user sees; the user switches the route to
  "LibriVox (archive.org)" to download directly.
- **Files are matched by exact name and size, and nothing else.** There is no checksum: archive.org offers only MD5
  and SHA-1, and the providers give none. The sizes come from archive.org; a provider copy that lacks a file or
  disagrees on a size is refused. A provider could in principle serve different bytes of the same length, and this
  check would not notice.
- **A copy offered only as one archive is refused (0.2.1).** TorBox stores a torrent of 100 files or more as one zip
  unless asked not to. The plugin adds with `allow_zip=false`, but a copy already in TorBox's shared cache keeps the
  form it was cached in: on 2026-12-24 TorBox's cache held `pride_and_prejudice_librivox` (317 files) as one zip.
  When the cached copy, or the item in the account, has none of the chosen chapter files, the plugin fails with
  "TorBox offers this recording only as one archive file (<name>.zip), so its chapters cannot be downloaded
  separately; use the LibriVox (archive.org) route for this book" and writes the same line to its activity log. A
  cached zip is refused before anything is added to the account. Removing the item from the account does not help
  while TorBox's cache holds the zip, so the reason points to the direct route only. Zip links are not used.
- **Every debrid failure writes one detail line before its error (0.2.2).** The activity log gets, for example, what the
  provider offered (file count, one archive or not, extensions), the HTTP status or the provider's error code, the
  provider state and percent before "could not fetch" or a stall, and the expected and actual bytes on a size mismatch.
  Never a URL, query, header, key, e-mail, account value or provider text: only numbers, flags and words that passed a
  character filter, and file names of the archive.org item itself.
- **At most 8 provider requests per call** (the torrent fetch and every provider API request count). A ninth is refused.
  The feed and metadata requests are counted separately (3 at most) and are not part of the 8.
- Provider requests never use the plugin's response cache, because a request or answer can carry the key.
- The key goes only to the provider's API host (`api.torbox.app`, `www.premiumize.me`). A request to any other host
  that carries the key is refused before it is sent, whether the key is in a header, the address or a text body, and
  whether it is written plainly, percent-encoded, form-encoded, base64, base64url or hex. An error message that holds
  the key in any of those forms is replaced by a short fixed one (`src/debrid/key-forms.ts`).
- Provider links last 50 minutes (`expiresAt`); the app asks for fresh ones when it needs them.

## Search (0.2.6)

The LibriVox feed's `title=` is an **exact** match, so "purcell" and "purcell ode" found nothing although "Purcell Ode
and Other Poems" exists. What the public APIs can do (recorded 2026-12-26, 20 requests, fixtures in
`fixtures/search-partial.json`):

- The feed answers `title=^Purcell` (starts with, any case, accents ignored). It cannot search inside a title, its
  `author=` is an exact surname only, and `title=^x` together with `author=y` answers 500 (so that pair keeps the exact
  title). Its titles often lack the leading article ("Pleasant Grove"), so "A Pleasant Grove" finds nothing there.
- archive.org's advanced search, limited to `collection:librivoxaudio`, finds words anywhere in a title or in the
  creator, ignoring case and accents. An item's `call_number` is its LibriVox id. archive.org is already on the plugin's
  list of hosts, so search added no host. Everything in that collection is a finished recording, so unfinished ones stay hidden.

A first page sends at most 3 requests (the same cap and 10 minute cache as before; one request before, two for
"first last"): the feed with `title=^<query>`; once more without the leading article when that finds nothing and the query
starts with one; and archive.org's search for the query's words (each in the title or the creator) when the feed
gave fewer than a page. Later pages continue the feed only. Results are ordered exact title, starts with, every word
in the title, then the author's books, without a repeat of an id; items that come from archive.org carry no narrators or
duration.

**When archive.org is down.** Title search depends on archive.org as well as the LibriVox feed. If the archive.org request
fails (offline, timeout, 429, 5xx, 404 or an answer that is not a search answer) and the feed already found at least one
finished recording, the search returns the feed's books in the normal order and writes one warning to the plugin's activity
log (no query, no address); it is not an error, and the contract has no way to tell the app the list is partial. If the
feed found nothing visible, the error stays (an empty list is never shown when the plugin could not really look). Nothing
of the partial result is cached: the response cache stores each request's own answer only after it succeeded, so the failed
archive.org request leaves no entry and the next search asks archive.org again (the feed's answer, which was complete, is
reused for up to 10 minutes). A failing feed request behaves as before. No fixed spacing between the requests of one
call is added; load is limited by the cap and the cache.

## The format tag (0.2.10, API 1.4)

A search result has the tag `MP3` when its catalogue record names an MP3 file for every section (`listen_url`). These are
the files that `getDownload` hands out. The plugin makes no request to find the format out and does not guess: a record
without sections has no tag, and neither has a result that came from archive.org's search, which names no files.

## Debrid hosts (`add-librivox-debrid`, design D8)

The manifest names the hosts the plugin uses itself: `librivox.org`, archive.org and its servers, `api.torbox.app` and
`www.premiumize.me`. It also names the usual file servers: `*.energycdn.com` (Premiumize) and `*.<region>.tb-cdn.st` for
the TorBox regions `weur`, `neur`, `ceur`, `nord` and `seur` (read from TorBox's public list on 2026-12-24).

**Any website, only for the download links (0.2.8, since API 1.3; owner decision of 2026-12-27).** TorBox and Premiumize hand out
links on servers that nobody can list in advance. The manifest therefore also has `"*"`, and the app shows "Can contact any
website". The plugin's own code is stricter than that permission. One function, `usableHost` in `src/hosts.ts`, decides:

- A host outside the named entries is used **only** for a link that TorBox's or Premiumize's API has just handed out in answer
  to the plugin's own request. The plugin passes that link to the app and never fetches it.
- Search, details, archive.org downloads and every provider API call stay on the named hosts. `fetchListed` is the only place
  that calls `host.fetch`, and `test/hosts.test.ts` fails if another one appears.
- A link must be `https` on port 443, without a user part, on a public name. Anything else is refused with "TorBox returned a
  link that is not usable" (or "Premiumize ..."), and the plugin log gets one line without the address.

**Updating from 0.2.7.** The new access needs the user's approval, so the app does not update the plugin by itself. The plugin
list shows "Update available"; the Update button on the plugin's screen opens "New: can contact any website". Settings and
keys are kept. Until then 0.2.7 keeps working with its old list.

**A TorBox link carries the key.** TorBox file links look like `https://<server>.<region>.tb-cdn.st/dl/...?token=<key>`.
The key is therefore in the link while it exists. The plugin never logs or stores it; the app keeps links in memory,
and on Android in an encrypted request store (Keystore key, excluded from backups) that is emptied when the transfer
ends. A download whose link holds a registered secret is transferred with its allowlist narrowed to the link's own
domain (`tb-cdn.st` in this example), so a redirect to any other domain is refused and the key cannot follow it. Premiumize
links carry no key, and the plugin refuses one that does.

**Status of the other entry points:** `search`, `getDetails` and `getDownload` all work.

`search` (`src/search.ts`):

- A title query sends `title=<text>`; an author query sends `author=<surname>` (the catalogue matches surnames
  only, so "Bram Stoker" is sent as `Stoker`); both together go in one request. Values are percent-encoded as
  UTF-8 by hand (`src/text.ts`; the sandbox has no `URL`).
- A several-word text that matches no title is asked once more as an author name (at most 2 requests a call).
- The catalogue's "not found" answer (an error-shaped body) is an empty page. A record without a usable id or
  title is dropped and one short `host.log.warn` says how many; the rest are kept (`src/records.ts`).
- Pages hold up to 20 items. A full page returns `nextPage` (`lv1.<query|author>.<offset>`); the token is
  validated strictly and a bad one is refused before any request.
- **Unfinished recordings (0.2.3).** A record whose `url_iarchive` is present but empty, null or not an archive link
  is a project still in progress: it cannot be downloaded, and the contract has no "not available" marker for an item,
  so it is left out of the results (one `host.log.info` says how many). `getDetails` and `getDownload` refuse it with
  `not-entitled` (reason `not-found`) and the message "This recording is not finished on LibriVox yet". A record with
  no `url_iarchive` key at all is not judged in search; `getDownload` still refuses it the same way. Tests:
  `test/unfinished.test.ts` (hand-built records, not recorded).
- No `coverUrl`: the feed has no cover field, and the plugin does not guess one.

Tests: `npx vitest run` (the gate runs them). They run on scrubbed, recorded fixtures (`fixtures/`, `fixtures/debrid/`)
with the placeholder key `TEST-KEY` and need no network. The BDD scenario "Provider flow on fixtures" runs the TorBox,
Premiumize and no-secrets test files in a child process with the repo's offline guard
(`tools/test/support/no-network.cjs`), which refuses and logs every connection attempt, and checks that the files pass
and the log is empty. `test/no-secrets.test.ts` scans every provider flow's logs, storage writes, errors and outgoing
requests for the key (in several encodings) and fails if a fixture is never used.

**Response shapes still unverified.** Most fixtures come from the owner's live probe of 2026-12-23 (values invented).
These are written from the providers' public documentation and not yet confirmed against a real answer; see
`fixtures/debrid/README.md` for the full table: TorBox `download_state: failed` text (`torbox-status-failed`) and the
503 body (`torbox-status-server-error`); Premiumize `account_limit_reached` and `rate_limit_reached` bodies
(`premiumize-add-quota`, `premiumize-add-rate-limited`), the errored-transfer shape (`premiumize-status-error`) and the
502 body (`premiumize-server-error`). The TorBox quota answer (`torbox-add-quota`) is from TorBox's published OpenAPI
with an invented body text. The plugin maps these by status and code, so a different body text costs only a less
specific message.

## Layout

- `manifest.json`: id, name, version, capabilities, network domains, `secureStorage: false`, bundle and icon.
- `src/index.ts`: the entry points, declared with `definePlugin`. `src/golpo-grants.d.ts` states the same
  grants for the types.
- `fixtures/`: recorded and synthetic answers to `host.fetch` (see its README).
- `test/`: vitest tests, run with `npx vitest run`.
- `icon.svg`: the plugin icon.
- `scripts/sign-dev.sh`: builds, signs and packs the plugin with a development key.

## Commands

Install once, then run the commands in this directory. None of them needs the network.

```sh
npm --prefix ../../packages/plugin_sdk ci   # builds the SDK's dist/ on install
npm install                                 # links the SDK as a dev dependency (file: path)
npx golpo-plugin validate                   # checks manifest.json
npx golpo-plugin build                      # bundles src/index.ts into plugin.js
npm run sign:dev                            # builds, signs and packs with the development key
```

`npm run sign:dev` writes `dist/org.golpo.librivox-dev.golpo`. Its key is generated on first use into
`.dev-keys/dev-signing.key` (git-ignored, never the first-party key, and never printed). The build runs in a
scratch copy, so the committed `manifest.json` keeps its empty bundle hash.

The SDK is linked with a relative `file:` path (`../../packages/plugin_sdk`), so the project has no absolute
paths. `tsconfig.json` maps `@golpoaudio/plugin-sdk` to the same SDK directory for editors.

The copy of development builds is produced by `make bundle-plugins` (`tools/bundle-plugins.sh`, REF-209): it builds in a scratch copy, signs with the TEST ONLY first-party key (the only key the app seeds as first-party today; `docs/first-party-key.md`), verifies, and writes `app/assets/plugins/org.golpo.librivox.golpo` plus `index.json`, both committed. `tools/bundle-plugins.sh --check` (run by `make check`) fails when they are stale after a source change: run `make bundle-plugins` and commit. The copy of release builds is in `app/release_plugins`, signed by the owner (`docs/first-party-key.md`).
