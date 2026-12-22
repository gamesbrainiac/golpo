# Golpo fake range server

A **Golpo test fixture**: a small HTTP file server for the download engine tests (`openspec/changes/add-search-and-downloads`,
capability `downloads`). It serves virtual files with `Range` support, validators, throttling and on-demand faults, so the
resume, restart, retry and verification scenarios can be exercised without a real store.

**Never deploy it.** It is a test double, plain HTTP, with no authentication. It binds to loopback (`127.0.0.1`) unless
`FAKE_RANGE_HOST` says otherwise. The download engine's HTTPS-only rule is a production rule: engine tests that talk to this
server need the test-only plain-HTTP allowance their task adds, or a TLS-terminating front.

## Run

Needs Node 22 or newer. No dependencies (only `node:http`).

```sh
node tools/fake-range-server/src/main.mjs      # http://127.0.0.1:8080
FAKE_RANGE_PORT=9000 node tools/fake-range-server/src/main.mjs
node --test tools/fake-range-server/test/server.test.mjs   # unit tests, in-process, no podman (also run by make test)
```

### In a podman container (podman only)

```sh
make fake-range-server-up     # builds localhost/golpo-fake-range-server:latest, podman run -d on 127.0.0.1:8080, waits for /healthz
make fake-range-server-down   # removes the container; succeeds when none runs
curl -s -D- -H 'Range: bytes=10-19' 'http://127.0.0.1:8080/files/a.bin?size=1000' -o /dev/null
```

The image is the pinned `node:24.8.0-alpine` of the mock store, non-root, read-only root filesystem, all capabilities
dropped. Only `127.0.0.1:<port>` is published (`FAKE_RANGE_PORT`, default 8080). The targets need podman and, on macOS, a
running machine; they never start one. They are not part of `make check`, which runs only the in-process unit tests.

## Files

`GET` or `HEAD` `/files/<name>?<parameters>`. The name is only a label (it appears in the default ETag). The body is a
deterministic function of the byte offset and `seed` (see `src/content.mjs`), so any range can be computed and checked
without storing a file.

| Parameter | Meaning |
| --- | --- |
| `size=N` | file size in bytes (default 1048576) |
| `seed=N` | changes the content (default 0) |
| `validators=both\|etag\|last-modified\|none` | which validators are sent (default `both`) |
| `etag="v"` | fixed ETag, quotes included (URL-encode them) instead of `"<name>-<size>-g<generation>"` |
| `throttle=B` | send about `B` bytes per second (ticks of 100 ms) |
| `dropAfter=N` | send `N` bytes of the body (counted from the range start), then destroy the connection |
| `status=NNN` | answer this 4xx/5xx status with a short text body instead of the file |
| `retryAfter=S` | add `Retry-After: S` to a `status` answer (use with `status=429`) |
| `wrongLength=D` | declare `Content-Length` = real body length + `D`. `D > 0`: the body is shorter than declared and the connection is then closed; `D < 0`: more bytes are sent than declared |
| `chunked=1` | send no `Content-Length`; the body is chunked (with `dropAfter` the connection is cut mid-chunk) |
| `ignoreRange=1` | ignore `Range` and `If-Range`, answer `200` with the whole body |
| `redirect=URL` | answer a redirect to `URL` |
| `redirectStatus=301\|302\|303\|307\|308` | status of the redirect (default 302) |
| `hops=N` | redirect `N` times back to the same path (counting down) before serving the file |
| `times=K` | apply the faults to the first `K` requests of this exact URL only (default: every request) |

Without a fault parameter the server behaves like a well-behaved origin: `Accept-Ranges: bytes`, a single `Range` gets `206`
with `Content-Range`, an unsatisfiable one gets `416` with `Content-Range: bytes */<size>`, several ranges or another unit are
ignored (`200`).

`If-Range` is honoured: when its value is the current ETag (strong, exact) or the current `Last-Modified` string the range is
served, otherwise the answer is `200` with the whole file. The default ETag and `Last-Modified` change when the file's
**generation** is bumped (below).

`times` counts per full URL (path and parameters except `times`), so "drop once, then serve" is
`/files/a.bin?size=104857600&dropAfter=62914560&times=1`: the first request drops at 60 MB, the resume request (same URL, with
a `Range` header) is served in full from the offset.

## Control endpoint

On the same port, under `/_control/`. Answers are JSON.

| Request | Effect |
| --- | --- |
| `GET /healthz` | `{"status":"ok"}` |
| `POST /_control/bump?path=/files/a.bin` | change the validators of that path (ETag and Last-Modified), as if the file changed on the server. Without `path` every file changes |
| `POST /_control/reset` | clear hit counters (so `times` starts over), generations and the request log |
| `GET /_control/requests` | the last 500 file requests: `n`, `method`, `url`, `range`, `ifRange`, `authorization`, `hit` and the answered `status` |
| `GET /_control/state` | request count, generations and hit counters |
| `GET /_control/sha256?size=N&seed=S` | the SHA-256 (hex) of the virtual file, for building descriptors |

The request log is how a test proves "the next request asks for bytes from 60 MB" or that descriptor headers such as
`Authorization` did not reach another host.

## Layout

- `src/server.mjs`: the server (`startFakeRangeServer({host, port})`, `createFakeRangeServer()`).
- `src/content.mjs`, `src/range.mjs`: deterministic bytes and `Range` parsing.
- `src/main.mjs`: CLI entry, `FAKE_RANGE_HOST` and `FAKE_RANGE_PORT`.
- `test/server.test.mjs`: unit tests (`node:test`).
- `Containerfile`, `container.sh`: the podman image and its run script.
