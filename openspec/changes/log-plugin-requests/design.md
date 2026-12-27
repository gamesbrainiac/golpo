# Design

## D1 Where entries are written

At the place that makes the request, not in the plugin bridge, so that refused requests, redirect hops and host-made requests (covers, samples, transfers) are covered by the same code. A guard test lists every caller of the secure HTTP client and the transfer engines and fails when one makes a plugin's request without an entry.

## D2 What an entry says

Method, address, purpose (fetch, redirect, sign-in, cover, sample, download, text), entry point and call id, status, content type, bytes sent and received, duration, and the hop number for a redirect. On failure: the stage (refused by the rules, name lookup, connection, TLS, waiting, reading, size limit, cancelled) and the rule or limit that applied, for example the host that is missing from `permissions.network`. The error the plugin itself receives does not change.

## D3 Addresses and secrets

Every entry passes the existing `SecretRedactor`. For `host.fetch` the query is shown after redaction, because a wrong parameter is the commonest fault. The address of an audiobook or text file is a bearer link: the existing requirement "Tokens in addresses never reach logs or screens" stays, so such an entry has the host, the file extension and the NAMES of the query parameters, never their values or the path. The same holds when a redirect leads there. User info never appears.

## D4 The detailed log

Per plugin, off at first, on the plugin's log screen. While on, entries of `host.fetch` also have request and response headers and at most 2,000 characters of a text body each way, redacted. Bodies are never kept for sign-in exchanges, for a request that carries a secret of the plugin in its body, for binary content or for file transfers. It turns itself off after 24 hours, because bodies may hold personal data and cost space. Backups hold neither the switch nor the log.

## D5 Limits

Request entries have their own bound (500 entries, 512 KB) beside the 1,000 entries of the plugin's own messages, so a chatty plugin cannot push out its own messages and the reverse. Many equal requests in a row (a download asking again and again) are folded into one entry with a count. Writing goes through the buffered store and never delays a request.

## D6 Schema

Prefer the existing `plugin_logs` table with its `fields`. If the separate bound needs a column, it is one migration with a test from the version before.
