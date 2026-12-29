# Audnexus fixtures

Answers that the offline tests replay through the SDK's `MockHost`, in the SDK fixture format. The request is always
`https://api.audnex.us/books/search?q=<title and author>&region=<region>`.

| File | What it holds | Source |
| --- | --- | --- |
| `recorded-titles.json` | nine public-domain titles, region `us` | recorded on 2026-12-29 and trimmed |
| `recorded-region-de.json` | "Dracula", region `de` | recorded on 2026-12-29 and trimmed |
| `recorded-nothing.json` | a book that does not exist: both searches of one lookup, empty | recorded on 2026-12-29 |
| `synthetic.json` | a record with nearly nothing in it, a 429 with `retry-after`, a 500 and a device that is offline | written by hand |

## What was changed in the recordings

- **Descriptions and summaries are invented.** The real ones belong to the publishers. So are the addresses of the
  covers; there are no pictures here.
- **Dropped:** ratings, reviews, genres, tags, ASINs of people and series, copyright years, and all headers but
  `content-type`. At most four narrators are kept per book.
- Titles, names, lengths, ISBNs, publishers, dates, languages and series are as the service gave them.

## Re-recording

`make record-fixtures` does not ask this service. To renew a recording, send the request of the entry by hand, at most
one a second, and make the same changes before it is committed.
