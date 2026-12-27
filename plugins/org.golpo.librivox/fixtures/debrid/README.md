# Debrid fixtures (TorBox and Premiumize)

Scrubbed answers for the debrid route of the LibriVox plugin (add-librivox-debrid, tasks 4.5 to 4.8), in the
SDK fixture format. They live in this subfolder so the direct-route tests, which load `fixtures/*.json`
and check the manifest allowlist, are unaffected. Load them with `loadFixtureDir(<plugin>/fixtures/debrid)`
or pass a copy of single files.

**Every file is one self-contained scenario.** Files for the same endpoint (for example
`torbox-cache-miss.json` and `torbox-cache-hit.json`) answer the same URL differently, so a test loads
the files it needs, not the whole folder. The status files use distinct ids (TorBox 4201 running, 4202
copying, 4203 ready, 4204 ready with a link in a region that the manifest does not name, 4500 server error), so those can be combined.

All values are invented. The key is `TEST-KEY` (`authorization: Bearer TEST-KEY`, `token=TEST-KEY`). The item
is `beacon_test_librivox` with three 64 kbps files; the info hash is `1111111111222222222233333333334444444444`.
No account id, customer id or e-mail appears. TorBox links are `https://nexus-1.weur.tb-cdn.st/dl/fixture/<file>?token=TEST-KEY`;
Premiumize links are on `0-cdn2-ovh-fra.energycdn.com`. Two files use an invented host that the manifest does not name (a link there is accepted since 0.2.8):
`nexus-9.zzreg.tb-cdn.st` and `files.unlisted-cdn.example`.

`test/fixtures-scrubbed.test.ts` checks the rules of design D12 on this folder (rules in `test/support/fixture-scrub.mjs`).

Source: "probe" = a shape in the design's probe table (the owner's live probe of 2026-12-23), written with
invented values. "unverified" = not in the probe table or its summary; written from the provider's public API
documentation shape as far as the design cites it, and to be confirmed against a real answer. The fixture
format has no room for a flag inside a file, so this table is the mark.

| File | Shape | Source |
| --- | --- | --- |
| `torbox-account` | `GET /user/me`: `plan`, `is_subscribed` | probe |
| `torbox-account-bad-key` | 401 `BAD_TOKEN` | probe (`NO_AUTH` is the same shape and is not a fixture: it has no header to match) |
| `torbox-cache-miss` | `checkcached` empty list | probe |
| `torbox-cache-hit` | `checkcached` list entry (`hash`, `name`, `size`, `files[]` with `id`, `name`, `size`, `short_name`, `mimetype`, `opensubtitles_hash`) | probe (DBR-405) |
| `torbox-add` | `createtorrent`: `torrent_id`, `hash` | probe |
| `torbox-add-quota` | 429 `ACTIVE_LIMIT` (TorBox answers its plan and slot limits with 429; the code is what the plugin maps) | TorBox's published OpenAPI (DBR-405); body text invented |
| `torbox-find-hit`, `torbox-find-miss` | `mylist?bypass_cache=true`: `data` is a list of torrents with `id`, `hash`, `download_state`, `download_present`, `files` | probe (DBR-405) |
| `torbox-status-missing` | 404 `ITEM_NOT_FOUND` from `myitem` | OpenAPI (DBR-405) |
| `torbox-status-failed` | `myitem` with `download_state: failed` | **unverified** (the state text) |
| `torbox-add-rate-limited` | 429 `RATE_LIMIT_EXCEEDED`, `Retry-After: 45` | probe (code and header named in the design) |
| `torbox-status-running` | `myitem`: `downloading`, `progress` 0.4 | probe |
| `torbox-status-stalled` | `myitem` 4207: `stalled (no seeds)`, `progress` 0, `download_finished: false` (the other "accepted, nothing moving" states `queued`, `metaDL`, `checkingResumeData` are this answer with another `download_state`, built in test/preparing-detail.test.ts) (DBR-703) | **unverified** (the state word was seen by the probe for 2 minutes; this answer is written from it) |
| `torbox-status-stalled-partial` | `myitem` 4208: `stalled (no seeds)` after a part was fetched: `progress` 0.936085, `availability` 0.936, no seeds, no peers, `eta` 8640000 (DBR-709) | the owner's tablet run of 2026-12-27: the state fields are the recorded values; id, hash, name and size are invented |
| `torbox-status-copying` | `myitem`: `uploading (no peers)`, `download_finished: true`, `download_present: false` | probe |
| `torbox-status-ready` | `myitem`: `completed`, `download_present: true`, `files[]` (ids, names, sizes) | probe |
| `torbox-cache-hit-zip` | `checkcached` list entry whose `files[]` is ONE `<item>/<item>.zip`, `application/zip` (DBR-603) | live answer of 2026-12-24 for `pride_and_prejudice_librivox` (one zip, 317 torrent files), written with invented values |
| `torbox-status-ready-zip` | `myitem` 4205: `cached`, `download_present: true`, `files[]` is one zip with `zipped: true` (DBR-603) | the owner's tablet item of 2026-12-24 as the lead described it, plus the OpenAPI file keys; invented values |
| `torbox-status-ready-separate` | `myitem` 4206: separate files with the OpenAPI file keys (`zipped: false`, `infected`, `hash`, `md5: null`), chosen 64 kbps files ids 1 to 3 among 128 kbps and image files (DBR-603) | OpenAPI `CreateTorrentResponse` example shape; invented values |
| `torbox-status-server-error` | 503 | **unverified** (body) |
| `torbox-links` | `POST requestdl/batch?token&torrent_id&redirect=false`, JSON body `{file_ids:[int]}`; `data` is a list of `{file_id, success, url, error}` | probe (DBR-405): live answer on `*.weur.tb-cdn.st`, link query holds only `token` |
| `torbox-links-unlisted-region` | the same on `nexus-9.zzreg.tb-cdn.st` | invented host, shape as above |
| `premiumize-account` | `account/info`: `premium_until`, `limit_used` | probe |
| `premiumize-account-bad-key` | 200, `status: error`, `authentication_failed` | probe |
| `premiumize-cache-miss` | `cache/check`: `response: [false]` | probe |
| `premiumize-cache-hit` | `response: [true]`, `transcoded`, `filename`, `filesize` (a string) | probe (DBR-406) |
| `premiumize-add` | `transfer/create`: `id`, `type: torrent` | probe |
| `premiumize-add-quota` | `account_limit_reached` | code from the design; body **unverified** |
| `premiumize-add-rate-limited` | `rate_limit_reached` | code from the design; body **unverified** |
| `premiumize-status-running` | `transfer/list`: `running`, `message` | probe |
| `premiumize-status-queued` | `transfer/list`: `queued`, `progress` 0, `message` "in queue" (DBR-703) | **unverified** (documented status word; the message text is invented) |
| `premiumize-status-copying` | `running`, "File n of N uploaded" | probe |
| `premiumize-status-finished` | `finished`, `folder_id`, `progress: null` | probe (DBR-406) |
| `premiumize-status-error` | `status: error` transfer | **unverified** |
| `premiumize-files` | `folder/list`: `content[]` of `file` entries with `name`, `size`, `mime_type`, `crc32`, `link`, `directlink`, `stream_link`, `unpackable` | probe (DBR-406) |
| `premiumize-files-unlisted-host` | the same with an unlisted host | invented host |
| `premiumize-server-error` | 502 | **unverified** (body) |
