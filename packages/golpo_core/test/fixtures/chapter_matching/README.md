# Chapter matching fixtures

Golden chapter lists for the `chapter-matching` features (`features/chapter-matching/`)
and tasks 3.2 to 3.7 of `add-companion-texts`. Every title is invented for Golpo; no
book text is included. The matching tasks (3.4, 3.5, 3.7) compare their output with the
`expected` block of each file; `test/support/chapter_matching_fixtures.dart` loads them
and `chapter_matching_fixtures_test.dart` checks that each file is self-consistent.

## Format

One JSON object per file:

| Key | Meaning |
| --- | --- |
| `scenarios` | Titles of the feature scenarios the file serves |
| `description` | What the pair exercises |
| `audio` | Audio chapters in playback order: `index` (stable id used by `expected`), `title`, optional `kind` (`credits`), `source` (`file` for a file used as a chapter, `single-file` for a whole-book chapter), `durationMs` |
| `text` | Text chapters in document order: `index`, `title`, `kind` (`chapter`, `part`, `story`, `front`, `back`), optional `part`, `words` |
| `expected.pairs` | One entry per audio chapter, in order: `audio`, `text` (a text `index`, or `null` for "Not matched") and `confidence` (`confident`, `uncertain`, or `null` when unmatched) |
| `expected.unmatchedText` | Text `index` values that no audio chapter maps to, when the file lists them |
| `expected.summary` | `text` (the sentence the card shows, "N of M audio chapters matched" plus ", K to check" when K > 0), `matched`, `total`, `toCheck`, `orderOnly` (the summary notes that matching used order only) |
| `expected.spokenSummary` | The whole sentence a screen reader reads |

Pairs are strictly increasing in the text `index` (the match is monotonic), and each
audio chapter maps to at most one text chapter.

Special files:

- `numbering-styles.json` has `cases` instead of audio and text lists: single title pairs
  with `match` (expected outcome) and `required` (the English cases the normaliser must
  get right; the others are informative).
- `manual-rows-survive.json` adds `manual` rows (origin `manual`) and the outcome after
  `audioChaptersReread` and `textReplaced` (`manual` rows kept, `dropped` count, `notice`).
- `single-file-no-chapters.json` expects no pairs, the message "This audiobook has no
  chapters" and the whole-book switch off by default.
- `large-500-by-500.json` stores a `generate` recipe instead of 1,000 titles; the
  performance test builds the lists from it.
