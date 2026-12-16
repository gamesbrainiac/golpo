# Project Gutenberg file hosts (task 4.11)

Checked by hand on 2026-12-16, 21:41 to 21:42 UTC, by task agent `txt-411`. Eight HEAD requests in
total, two seconds apart, one at a time, no retries, no GET fallback (HEAD was answered for every
URL). No search page, OPDS feed or `/ebooks/search` URL was requested. Nothing was downloaded
beyond headers.

## User-Agent

```
Golpo/0.1.0 (plugin org.golpo.gutenberg; +https://contact.invalid/golpo-gutenberg-demo)
```

`0.1.0` is a placeholder plugin version: no plugin manifest exists in the tree yet (task 4.5 is not
done). Task 4.9 must use the version from the real manifest.

## Ebooks

- 345: Dracula, the ebook named by design D13 and the test book.
- 75000: a guess. The repository holds no ebook number issued within the last year (the only
  numbers in the tree are 345 and the unknown-id sentinel 999999999), so no justified choice was
  possible without an extra request. The file dates returned (last-modified 2026-09-29) suggest a
  recent file, but that is not proof of the issue date.

## Requests

| # | URL (requested) | Method | Status | Redirect chain | Final host | Content type | Content length |
|---|---|---|---|---|---|---|---|
| 1 | https://www.gutenberg.org/ebooks/345.epub3.images | HEAD | 200 | 302 to `https://www.gutenberg.org/cache/epub/345/pg345-images-3.epub` | www.gutenberg.org | application/epub+zip | 602934 |
| 2 | https://www.gutenberg.org/ebooks/345.epub3.noimages | HEAD | 404 (failed; not retried) | none | www.gutenberg.org | text/html | 6560 |
| 3 | https://www.gutenberg.org/ebooks/345.kindle.images | HEAD | 200 | 302 to `https://www.gutenberg.org/cache/epub/345/pg345-images.mobi` | www.gutenberg.org | application/x-mobipocket-ebook | 774463 |
| 4 | https://www.gutenberg.org/ebooks/345.txt.utf-8 | HEAD | 200 | 302 to `https://www.gutenberg.org/cache/epub/345/pg345.txt` | www.gutenberg.org | text/plain; charset=utf-8 | 890348 |
| 5 | https://www.gutenberg.org/ebooks/75000.epub3.images | HEAD | 200 | 302 to `https://www.gutenberg.org/cache/epub/75000/pg75000-images-3.epub` | www.gutenberg.org | application/epub+zip | 3562301 |
| 6 | https://www.gutenberg.org/ebooks/75000.epub3.noimages | HEAD | 404 (failed; not retried) | none | www.gutenberg.org | text/html | 6560 |
| 7 | https://www.gutenberg.org/ebooks/75000.kindle.images | HEAD | 200 | 302 to `https://www.gutenberg.org/cache/epub/75000/pg75000-images.mobi` | www.gutenberg.org | application/x-mobipocket-ebook | 3758503 |
| 8 | https://www.gutenberg.org/ebooks/75000.txt.utf-8 | HEAD | 200 | 302 to `https://www.gutenberg.org/cache/epub/75000/pg75000.txt` | www.gutenberg.org | text/plain; charset=utf-8 | 274237 |

Content length is the value of the final response (the 302 responses are about 310 bytes each).
Requests 1 to 8 are the 8 initial requests; none was repeated.

## Findings for task 4.9

- Hosts: every download touched `www.gutenberg.org` and no other host. The manifest allowlist
  `www.gutenberg.org` is sufficient; no extra file host is needed.
- URL patterns (the `/ebooks/` form redirects to the `/cache/epub/` file on the same host):
  - EPUB with images: `https://www.gutenberg.org/ebooks/<id>.epub3.images`, which redirects to
    `/cache/epub/<id>/pg<id>-images-3.epub`. The `-3` revision suffix is not stable across books
    (345 and 75000 both have it, but this is a single observation).
  - EPUB without images: NOT VERIFIED. `/ebooks/<id>.epub3.noimages` returned 404 for both books.
    The no-images pattern must be chosen again before 4.9 relies on it (for example
    `/ebooks/<id>.epub.noimages`). That needs a new owner decision, since the request budget is spent.
  - Kindle: `https://www.gutenberg.org/ebooks/<id>.kindle.images`, which redirects to
    `/cache/epub/<id>/pg<id>-images.mobi`.
  - Plain text UTF-8: `https://www.gutenberg.org/ebooks/<id>.txt.utf-8`, which redirects to
    `/cache/epub/<id>/pg<id>.txt`.
- Failed: the no-images EPUB pattern (two 404s). Nothing else failed.
- Redirects were same-host only. The `User-Agent` was not checked against the download manager;
  that is task 4.9's job.
