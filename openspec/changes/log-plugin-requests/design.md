# Design

## D1 Where entries are written

At the place that makes the request, not in the plugin bridge, so that refused requests, redirect hops and host-made requests (covers, samples, transfers) are covered by the same code. A guard test lists every caller of the secure HTTP client and the transfer engines and fails when one makes a plugin's request without an entry.

Audiobook and text files are fetched by one of three engines (Dart, Android, iOS). All three report the same few failures in the same fixed words, so their entries are written once, in Dart, by `LoggedTransferEngine`, which the downloads composition wraps around the engine; no native code changes. One transfer is one entry. Its redirects and the engine's own retries are not entries of their own, because no engine reports them; a refused redirect is explained in the entry of the file. A file that ended while Golpo was not running gets its entry at the next launch, without an address (it is never stored). An entry never repeats an engine's text: known ones are explained in fixed sentences, others are only called unknown.

## D2 What an entry says

Method, address, purpose (fetch, sign-in, cover, sample, download, text), entry point and call id, status, content type, bytes sent and received, duration, and the hop number for a redirect. An entry of an audiobook file has its number in the book, because its path is hidden and files that fail alike would else be folded into one. On failure: the stage (refused by the rules, name lookup, connection, TLS, waiting, reading, size limit, cancelled) and the rule or limit that applied, for example the host that is missing from `permissions.network`. The error the plugin itself receives does not change.

A redirect is not a purpose of its own: a hop keeps the purpose of the request it belongs to and has a hop number from 1. The stages also include "queue", for a request whose time ran out before it had a free place. A server that answers with an error status did answer, so its entry has a status and no stage, and is a warning.

The entry is a row of `plugin_logs` whose `fields` have a fixed shape with a version number, documented at the top of `packages/golpo_plugin_host/lib/src/logging/request_log.dart`; `PluginRequestInfo` reads it. The screen and the SDK use that shape.

## D3 Addresses and secrets

Every entry passes the existing `SecretRedactor`. For `host.fetch` the query is shown after redaction, because a wrong parameter is the commonest fault. The address of an audiobook or text file is a bearer link: the existing requirement "Tokens in addresses never reach logs or screens" stays, so such an entry has the host, the file extension and the NAMES of the query parameters, never their values or the path. The same holds when a redirect leads there. User info never appears. A sign-in address shows its origin and path and only the names of its query parameters: `state` and the code are as good as a password for a short time. A sample is a file, so it follows the rule for files; so does a file address that a plugin fetches while it makes a download link. An address is cleaned of control characters and hidden marks, then redacted as a whole, and only then cut to 1,000 characters, so that no secret is stored in half.

The device's player opens some samples by itself. Golpo writes that it did so and whether it worked, but sees no status and no sizes.

## D4 The detailed log

Per plugin, off at first, on the plugin's log screen. While on, entries of `host.fetch` also have request and response headers and at most 2,000 characters of a text body each way, redacted. Bodies are never kept for sign-in exchanges, for a request that carries a secret of the plugin in its body, for binary content or for file transfers. It turns itself off after 24 hours, because bodies may hold personal data and cost space. Backups hold neither the switch nor the log.

How it is kept safe:

- The switch is `PluginLogStore.detail` (`RequestLogDetail`): the time it ends, as a setting that no backup holds and that is deleted with the plugin. It counts both when a request starts and when its entry is written.
- A body is redacted before it is cut. Of an answer the first 8,000 characters are taken, without the word that their end would cut; links to files are shortened as in D3, all links while a download link is made; then secrets are hidden and the rest is cut to 2,000.
- A request's body is checked as a whole, up to 32 KB. When it holds a registered secret, something that looks like one, or is larger, neither body of that request is kept: the answer may repeat it. The check is made again when the log is read, for a secret learned later.
- A sign-in is recognised by its entry point (`signIn`, `signOut`) and by the words of such an exchange (`grant_type`, `code_verifier`, `access_token` and the like) in the address or in either body, because plugins also renew access during a search.
- Header values are hidden by the redactor's rules, by a wider list of names, and when a secret is split over several headers.
- A body that is left out has a note that says why: `sign-in`, `secret`, `binary` or `too-large`.

Entries that were detailed stay in the log after the switch is off, until newer ones push them out or the user clears the log.

## D5 Limits

Request entries have their own bound (500 entries, 512 KB) beside the 1,000 entries of the plugin's own messages, so a chatty plugin cannot push out its own messages and the reverse. Equal requests directly after one another (a download asking again and again) are folded into one entry with a count and the time of the last; anything between them starts a new entry. Writing goes through the buffered store and never delays a request.

## D6 Schema

No migration. Request entries are rows of `plugin_logs` with `from_host = 2` (1 is any other entry of the host), which gives them their own bound. The value is set only by the host, so a plugin cannot write a message that passes for a request entry.

## D7 The screen

The list, one entry, a copy and an export show only what the store returns, redacted as it is read. A copy reads the entry again first, and an export reads the log again after its warning, so a secret learned meanwhile is hidden. An address in the list is the stored one without `https://` and with `?…` for its query; the entry shows it whole.

The detailed log, export and clear are under "Log options", closed at first, so that the entries are near the top at 200 % text; its closed row says until when the detailed log is on. At the top the list follows the log. Once the user has scrolled, the listed entries keep their places, and a button over the list says how many are new.

The export has one line per entry: time (UTC), level, who asked, the readable message, and all fields as JSON.
