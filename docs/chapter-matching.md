# Chapter matching

A book can have a companion text (an EPUB, MOBI or TXT file) linked to its audiobook. Chapter
matching decides which text chapter goes with which audio chapter, so the Text tab can follow the
audio. This page describes how it works and where it stops working. The requirements are in
`openspec/changes/add-companion-texts/specs/chapter-matching/spec.md`; the behaviour is checked
by the scenarios in `features/chapter-matching/`.

Matching only ever works on **chapter titles and chapter order**. It does not use the sound of the
audio, read the text, or place a position inside a chapter. After matching, chapter lengths may suggest one
correction, which the user accepts or not ("A shift the lengths show"). The estimated position inside a matched chapter
is a second, separate step built on top of the matches: see "The estimate in plain words" and
"Position estimate" below. A third, optional step can correct that estimate by listening to a few
seconds of the audio, on an iPhone and on Android 13 and later: see "Finding the place by listening".

All of the matching code is pure Dart in `packages/golpo_core/lib/src/companion/matching/`. The
alignment is a function of two lists of strings: no clock, no randomness, no locale, no network and
no plugin. A test (`packages/golpo_core/test/companion/matching/golden_test.dart`) scans the
folder and fails if one of those appears.

## What is matched to what

- **Audio side** (`audio_chapters.dart`): the chapter list the player shows, so the audio chapter
  numbers stored with a match are the numbers the player reports. Three cases, in this order:
  1. the book has stored chapter metadata (`AudioChapterOrigin.metadata`);
  2. otherwise several files: one chapter per file, titled by the file name without its extension,
     "Part N" when that is blank (`files`);
  3. otherwise one chapter for the whole book (`wholeBook`).
  At most `AudioChapterLimits.maxChapters` (5000) are read.
- **Text side**: the chapter titles of the converted text, in reading order. A text with no
  detectable chapters has one chapter.
- **Result**: one row per audio chapter. A row names one text chapter or none. A text chapter
  with no row pointing at it is "unmatched text" and is still readable.

## Title normalisation

`normalise.dart` (with `title_fold.dart` and `title_lexicon.dart`) turns a title into numerals and
a name. The same normalisation is applied to both sides.

- **Folding**: one pass over at most `CompanionTextLimits.maxMatchTitleChars` (512) code points.
  Full-width forms, Unicode digits (Arabic-Indic, Devanagari and others), circled and superscript
  digits, Roman numeral characters and ligatures are folded to plain forms; zero-width and bidi
  controls and combining marks are dropped; quotes and apostrophes vanish inside words; other
  punctuation and white space separate words; text is lower case without diacritics. Letters and
  digits split apart ("file01" is "file" and "01"). A trailing file extension is removed first
  (`mp3 m4a m4b aac ogg opus flac wav wma txt`).
- **Numerals** are read from digits ("4", "04", "4th"), English number words ("four", "twenty-one",
  "one hundred and five", "fourth", "the twenty-first", up to 999,999) and strictly valid Roman
  numerals (1 to 3999, any case). At most `maxMatchTitleOrdinals` (8) numerals are kept per title.
- **Keywords** that say what is numbered (`TitleLexicon.english`): chapter (`chapter chap chapters ch`,
  and also `stave` and `canto`), part (`part parts pt`), book (`book books bk`), section
  (`section sections sec`), volume (`volume vol`), episode (`act episode`) and track (`track file
  disc disk cd`). The abbreviations and the ordinary words (`ch sec pt bk act episode track file disc
  disk cd`) count as keywords only when a numeral follows. Up to three connector words (`the no nr
  number`) may stand between a keyword and its numeral ("Chapter No. 4"). "The fourth chapter" and
  "Second Part" are read too.
- **Bare numerals** at the start of a title with no keyword ("XII. The Storm", "4. The Storm",
  "01 - The Lamp") count as a numeral of kind `bare`, which fits any keyword kind.
- **Lone Roman letters** ("V", "C", "M", and words such as "mix") are numerals only after a keyword,
  or as the whole title, or at the start of a title when a neighbour in the same list is a Roman
  numeral one apart (`normaliseChapterTitles` resolves "IV", "V.", "VI" together).
- **Ranges**: "Chapters 4-5", "4 to 5", "4 through 5", "4 & 5" are read as starting at the first
  number, with the end remembered. The end must be written like the start, be larger, and close the
  title or be followed by punctuation, so "Chapter 4 - 5 Ways" and "Part 1 - Chapter 2" are not
  ranges. "Chapter one and two" is not a range.
- **Name**: what is left after dropping the noise words `the a an` and the keywords with their
  numerals.
- **Language**: the lexicon is English only. `TitleLexicon.merge` is the extension point for other
  languages; none are shipped.

## Front and back matter

`matter.dart` classifies a title as body, front matter or back matter by name: title page,
contents, preface, foreword, introduction, dedication, copyright, licence (placed by position),
opening and end credits, disclaimer, about the edition, acknowledgements (by position), Project
Gutenberg header and footer, afterword, appendix, notes, glossary, index and about the author.
Matter takes no part in numbering. It pairs only with matter of the same kind, or (weakly) with a
body title that starts with the matter's name ("Preface" against "Preface to the Second Edition").

## Scoring

`score.dart` scores one (audio title, text title) pair from 0 to 1. A score of 0 means the pair
must not be matched. The weights, with their values:

| Constant | Value | Used when |
| --- | --- | --- |
| `kExactTitleScore` | 1.0 | Same normalised title (also: same name, no numbers to compare) |
| `kOrdinalAgreeScore` | 0.9 | Same finest numeral (same kind, or one is bare; coarser levels agree) |
| `kNameDisagreePenalty` | 0.15 | Taken from 0.9 when both titles have names and share no word (0.75) |
| `kNameJaccardWeight` | 0.7 | Names without numbers: 0.7 times the word overlap (Jaccard) |
| `kNameContainedScore` | 0.75 | All significant words (at least two) of the shorter name are in the longer one |
| `kNameContainedOneWordScore` | 0.6 | The same with a single shared significant word |
| `kMatterKindScore` | 0.8 | Two matter titles of the same kind, names differ |
| `kMatterPrefixScore` | 0.6 | Matter title against a body title that starts with it |
| `kRangeStartScore` | 0.65 | One title is a range and the numbers agree at its start |
| `kRenumberedScore` | 0.6 | Equal names, different numbers (a renumbered edition) |
| `kNeutralScore` | 0.2 | Nothing to compare ("Chapter 5" against "The Garden") |
| `kOrderOnlyScore` | 0.75 | A pair made by the order-only fallback |
| `kOverLimitScore` | 0.5 | A pair made by the over-limit fallback |

Contradicting numbers with different names score 0. `kContainmentStopWords` (`of in on at to for
with by from and or his her its my our their is as`) are ignored when testing containment, and equal
word sets in another order are not containment. The values marked "chosen" in the code are
judgement calls: the design (D8) gives only 1.0, 0.9, 0.7, the uncertain threshold and the
order-only ceiling.

## Alignment

`align.dart` (`alignChapters`) finds the best pairing with dynamic programming over the pair
scores.

- **Order-preserving**: pairs never cross; both the audio and the text positions increase.
- **One to one**: a text chapter serves at most one audio chapter, and the other way round.
- **Gap penalty**: the result maximises the sum of pair scores minus `kGapPenalty` (0.15) for every
  chapter left unmatched on either side. A skipped chapter costs less than a weak pair gains, but
  one coincidence cannot pay for jumping over several chapters. Ties prefer matching, then leaving an
  audio chapter unmatched, then a text chapter.
- **Order-only fallback**: when no body pair scores above `kOrderOnlyCeiling` (0.3), both sides hold
  the same number of body (non-matter) chapters, and no pair at the same rank has contradicting
  numbers, body chapters are paired by rank at `kOrderOnlyScore`. The summary then says the match
  was by order ("Track 01" to "Track 12" against twelve unrelated titles, or files named
  `file01.mp3`).
- **To check (uncertain)**: a pair is uncertain when its score is below `kUncertainBelow` (0.7), or
  when both neighbouring matches sit at another audio-to-text offset than this one (an isolated
  pair). Uncertain matches still make the reader follow; the card says "N to check" and offers
  "Review chapter matches".
- **Summary**: "N of M audio chapters matched", plus ", K to check" when K is above 0. M counts all
  audio chapters, opening credits included.
- **The cap**: more than `kMaxAlignChapters` (1000) chapters on either side skips scoring (the
  matrix would be too large for untrusted input). The first min(n, m, 1000) chapters are paired by
  position at `kOverLimitScore` (0.5), all uncertain, and the result is flagged `overLimit`. A
  one-file audiobook without chapters (`wholeBook`) is not aligned at all: nothing is matched.
- **Algorithm version**: `kAlignAlgorithmVersion` (now 2: `stave` and `canto`, ranges, name
  containment) is part of the fingerprint of stored matches. Bump it whenever a change can alter a
  result; every book is then re-matched once, and manual rows are kept (next section).

## Manual changes

On the Review chapter matches screen (`app/lib/features/companion_text/review/`) the user can:

- **Change a match**: pick a text chapter for an audio chapter. The row becomes manual (confidence
  1, never "to check") and the later chapters move with it (next section). If another manual row
  holds that text chapter, the edit is refused (`MatchEditProblem.textChapterTaken`).
- **No match**: set an audio chapter to "No match". This is a manual row with no text chapter and
  stays unmatched on re-matching. It moves no other row.
- **Undo**: after a change a bar says what happened ("Audio chapter 6 changed. 12 later chapters
  moved too.") and offers Undo. It has no time limit; it goes with the next change, a reset, or when
  the screen is left. The changed row has the same as the screen reader action "Undo this change".
  One step: `ChapterMatcher.undo` puts back every row with its origin and the correction points the
  change discarded, and refuses when the matches have changed since.
- **Reset to automatic**: after a confirmation, every manual row is discarded and every row is
  computed again.

### A correction moves the later chapters

Many audiobooks only count on: "Chapter 6" is really chapter 5.5 or an interlude, and from there
every match by number is one off. One correction puts the rest right. `manual_shift.dart`
(`ManualShift`) applies the manual rows to the automatic alignment. For the rows between a corrected
row and the next one the user corrected:

1. **The correction agrees with the automatic match**: nothing moves. It agrees when it names the
   same text chapter, or when automatic matching left the row open and the text chapter lies between
   the matches around it. Open rows right after such a one are filled in order, up to the next
   automatic match.
2. **Otherwise the rows are counted**: each takes the next text chapter. A number that says something
   else ("Chapter 7", "7", "VII", "Track 07") is ignored. Only a jump in the audio's own numbers
   ("Chapter 7" straight after "Chapter 3", an abridged recording) skips as many text chapters.
3. **A real name keeps its row** ("The Storm" on both sides), and the count goes on from there. A
   counted row before it that would now sit after it has no match. A name counts when the names agree
   at `kUncertainBelow` (0.7) or better and it picks out one chapter; the book's title in every file
   name does not. A name used several times without numbers ("Interlude") counts when both lists have
   it equally often.
4. **Front and back matter, credits and part headings** ("PART TWO") keep their own match and use up
   no chapter.
5. **Past the end** of the text the remaining rows have no match.

A counted row has confidence `kCountedScore` (0.75) and is not "to check", unless both titles have
real names that share no word (`kCountedNameDisagreesScore`, 0.5). Rows before the corrected one do not
change, except a row that would now sit after it or uses its text chapter: that one has no match.
A manual row may go back (an interlude read early); the count then follows the nearest manual row
above.

| Audio | Text | Corrected | Before | Now |
| --- | --- | --- | --- | --- |
| 1 to 9 | 1 to 5, 5.5, 6 to 8 | 6 to 5.5 | 7, 8 stay on 7, 8; 9 has no match | 7, 8, 9 on 6, 7, 8 |
| 1 to 7, "The Storm", 9 | 1 to 5, 5.5, 6, "The Storm", 8 | 6 to 5.5 | 7 and 9 have no match | 7 on 6, "The Storm" stays, 9 on 8 |

The result depends only on the titles and the manual rows, so an edit, a re-match and a restored
backup give the same rows, and nothing extra is stored. `kAlignAlgorithmVersion` was not raised for
this rule: a book corrected before it keeps its rows as the user left them. There a new correction
works out only the rows from it to the next manual row (`correctMatch`); a real re-match (changed
chapters, a restored backup) applies the rule to the whole book.

### A shift the lengths show

`length_shift.dart` (task 3.31) notices the commonest case of the section above by itself, and asks.
**Nothing ever moves without a tap.** It is the gap check of
[chapter-length-study.md](chapter-length-study.md), which has the reasons and the numbers.

- **Where it looks**: only where the titles leave a text chapter without audio before later matches
  (text 1 to 5, 5.5, 6 to 8 against audio 1 to 9). When several are left out there, it takes the last one
  that is not front or back matter or a part heading.
- **What it asks**: do the lengths fit better if the audio counts on from that text chapter? The moved
  matches are the ones `ManualShift` gives, so it measures what the user would get.
- **How it measures**: 20 seconds are taken off each chapter for the spoken intro. The book's pace is the
  median of words per second. A chapter's misfit is the logarithm of its distance from that pace, divided by
  the book's usual spread and capped. The gain is the total misfit of today's matches minus that of the
  moved ones. Only chapters that have a match today count.

| Constant | Value |
| --- | --- |
| `kShiftIntroSeconds` | 20 |
| `kShiftMinSpokenShare` | 0.3 of a chapter is kept when the intro is taken off |
| `kShiftMinSpread`, `kShiftMaxSpread` | 0.10 (never taken as less) and 0.25 (above it: no suggestion) |
| `kShiftMisfitCap` | 5 |
| `kShiftMinGain` | 8 (the gain must be larger) |
| `kShiftMinMatched` | 8 |

- **Skipped**: fewer than 8 matched chapters, a title that is a range on either side, any manual row ("No
  match" too), an audio chapter or file of unknown length, no stored word counts, an audiobook without
  chapters, more than 1000 chapters.
- **What the user sees**, on the card and on the review screen: "From audio chapter 6 on, the text seems to
  be one chapter off." with **Move it by one chapter** and **Leave it**. It is not announced.
- **Move it by one chapter** (`ChapterMatcher.applyShift`) is an ordinary correction of that chapter, with the
  same Undo; after a tap on the card, Undo is on the card. It is refused when the matches have changed
  since. After Undo the question is there again, because it has not been answered with "Leave it".
- **Leave it** (`dismissShift`) is remembered for the text: see "Storage". It survives a restart, a reset and
  a re-match. Another text that takes the link starts without it.
- **When and at what cost** (`shiftSuggestion`): after the match summary is there, only for the card and the
  review screen, never when a text is opened for reading. It reads the stored word counts and never
  builds them. The comparison runs on another isolate; 500 chapters take about 3 to 9 ms on a Mac. The last
  answer is kept, so asking again reads no word counts.
- **Against the study**: the study took today's matches as "number to number" and moved every later chapter by
  one. With titles that are only numbers, the app's own matcher gave the same matches, gain and verdict in all
  4,816 cases made from the study's books with its scripts (nothing suggested in the 2,752 correct ones). With the
  Gutenberg chapter names added on the text side it differs for a few books with unusual headings: there it
  suggests somewhat less, and still nothing wrong.

## Re-matching and relinking

`ChapterMatcher.ensure` (`chapter_matcher.dart`) is cheap when nothing changed. It reads both title
lists, clips each to `maxStoredMatchChapters` (5000) chapters of at most 512 characters, computes a
fingerprint, and compares it with the stored one. The fingerprint hashes the algorithm version,
the no-chapters flag, and the normalised titles and counts of both lists (`rematch.dart`), so
renaming "Chapter 1" to "CHAPTER I." does not trigger a re-match. Only a difference runs the
alignment.

When it does run, manual rows are carried over (`carryManualRows`) and the rows after them follow the
rule above. Old chapters are found in
the new lists by normalised title plus occurrence number; a chapter whose title is not found
follows its index if both lists have the same length (a rename) and is gone otherwise. A manual
row whose audio or text chapter is gone, or that collides with another manual row, is dropped.
The result reports it: "1 manual match was dropped" or "N manual matches were dropped".

Matching runs when a text is linked (`recomputeAfterLink`), whenever the card or the reader asks
for the matches, and after a cache rebuild. Operations on one book run one after the other. Matches
belong to the linked text: with no linked text nothing is computed and nothing is shown. Unlinking
with "Keep file" keeps the stored rows and manual rows; relinking the same text to the same book
brings them back, and they are removed when the file or the audiobook is deleted or another text
takes the link (task 1.26).

## Storage

`match_store.dart` keeps the matches in two places, with no schema of its own:

- table `text_chapter_matches`: one row per audio chapter (book, audio chapter index, text chapter
  index or null, origin `auto` or `manual`, confidence);
- one `settings` row per book, key `companion.matches.<book id>` (JSON, version 1): the
  fingerprint, the text id, the flags (order only, no chapters, over limit), the audio indexes of
  the uncertain pairs, whether the user refused the suggested correction (`shiftDismissed`), and the
  chapter titles of both lists, so a later re-match can carry manual rows over by title.

Each write replaces all rows of the book and the settings row in one transaction. The titles
kept are capped by `maxStoredMatchChapters` (5000) per side and `maxMatchTitleChars` (512)
each. Rows without the settings row (a restored backup, an older build) count as stale and are
computed again. The matches are derived data and are not part of a backup; the manual rows
travel in the `companionTexts` backup section.

## Following the audio

`text_follow_controller.dart` is a pure state machine; the UI feeds it audio chapter changes,
matches, reader scroll reports, the indicator tap and tab changes, and carries out the jumps it
asks for. It has two states, following and free.

- **Following**: entering a matched audio chapter while the Text tab is open issues one jump to
  the matched text chapter, announced politely. One jump runs at a time; chapters entered meanwhile
  coalesce to the last one. Entering an unmatched audio chapter issues nothing: the reader stays and
  a note says "No matching text for this chapter" for a few seconds, and the indicator is red and
  disabled, named "No matching text for this audio chapter". Uncertain matches are followed like confident ones. Playback state
  does not matter: a seek while paused is the same input.
- **Free**: any user scroll, text contents pick or internal link turns following off. A scroll
  caused by the controller's own jump does not. A user scroll while a jump is in flight wins. While
  free, audio chapter changes and match changes never move the reader.
- **Turning it back on**: tapping the indicator (the position button in the top row) or, while finding the
  place by listening works, play, wherever it is pressed; switching to Cover and back to Text; or "Listen
  from this chapter".
- **Opening the Text tab**: the first time for a book it shows the matched chapter of the playing
  audio chapter, unless a reading position was saved in that same chapter while the user was reading
  by hand; the saved place then wins. While "Find the place by listening" is on, it always shows the
  estimated place.
- **Listen from this chapter** (`app/lib/features/player/text/chrome/listen_from_chapter.dart`):
  offered when the text chapter in view matches an audio chapter other than the playing one. It
  seeks to the start of that audio chapter through the engine's chapter navigation, keeps the
  play or pause state, and sets following. It is not shown when the reader already shows the
  matched chapter, and a text chapter with no audio shows the note "No matching audio chapter"
  instead.

## Auto-scroll

`position/auto_scroll_policy.dart` (`AutoScrollPolicy`) decides when the reader scrolls by itself
while following. It is pure Dart with an injected clock. The app samples it about once a second
(`kAutoScrollSampleRate`) and carries out the one `ScrollCommand` it may return; a command names a
text chapter, a block and a fraction of the block, never pixels.

| Constant | Value |
| --- | --- |
| `kAutoScrollZoneTop`, `kAutoScrollZoneBottom` | 0.15 and 0.65 of the viewport height (the comfortable zone) |
| `kAutoScrollMinInterval` | 2 s since the last scroll |
| `kAutoScrollAnchor` | 0.30: the estimated place goes to 30 percent of the viewport |
| `kAutoScrollDuration` | 400 ms ease-out; an instant jump when reduced motion is on |

- A scroll is issued only when the estimated place leaves the zone, so
  a paragraph longer than the page scrolls along. A need inside the interval waits and is issued when the interval has passed, if it
  still exists.
- A backward move (a seek) scrolls only when the block, or the place in a long block, is out of view. Seeks are not detected as
  such: backward is the estimated place compared with the previous sample's.
- Free never scrolls, including on audio chapter changes, and drops any pending need. Following again
  (a free to following change, `refollowed()`) lands once at the estimate whatever the interval.
- A chapter change lands at the new chapter's estimate. While a `FollowJump` is in flight
  (`TextFollowState.jumpPending`) the policy issues nothing, and `followJumpLanded()` on its
  settling counts as the landing, so one event never scrolls twice. After an `openSaved` jump
  (`atEstimate: false`) nothing scrolls until the estimate has been seen inside the zone.
- A very short chapter (`EstimateKind.startOnly`) gets one landing at its start, then nothing.
- Reduced motion changes only `animated`; the decisions and the zone are the same.
- 9 simulated hours at 1 Hz over 810 blocks gives 345 scrolls, about one per screenful, none closer
  than 2 s.

### In the app (task 3.21)

`app/lib/features/player/text/auto_scroll/text_auto_scroll.dart` (`TextAutoScroll`) is the one object
per open reader that drives the policy; `ReaderScreenBody` creates it and feeds it.

- **Sampling.** A 1 s periodic timer runs only while the Text tab is shown, the app is in the
  foreground and something can change (playing, the position moved since the last sample, or the policy
  waits for its interval or for a scroll to end). A paused player with a still position stops the timer;
  a seek or a play starts it again. The estimate comes from `ChapterEstimateSource.watch` (so
  correction points and the whole-book switch reach it with no change here), keyed by the follow
  controller's audio chapter; nothing is sampled while playback is in a chapter the follow controller
  has not entered yet, so one chapter change never scrolls twice.
- **Reader API** (`reader/reader_placement.dart`, implemented by `ReaderController`):
  `viewportFacts(chapter, block, fraction)` gives the policy's `ViewportFacts` from the laid-out row
  (`notLaidOut` for another chapter or a block not built); `placeAt(chapter, block, fraction, anchor,
  animated, duration)` puts that place at `anchor` of the viewport height (ease-out when animated and the
  block is built, otherwise the landing logic of a jump, instant) and answers finished, interrupted (the
  user took over) or unavailable; `setMarker` (the estimated place). The first block of a chapter is never put lower than its
  own top at the top of the view, so a chapter change does not show the end of the chapter before it.
- **Callbacks.** `scrollFinished` / `scrollInterrupted` from the result of `placeAt` and from the
  reader's user-scroll report; `followJumpLanded` right after `jumpSettled` (a jump to the estimate goes
  to the estimated paragraph when its estimate is known, else to the chapter start and the next sample
  lands at the estimate; an `openSaved` jump passes `atEstimate: false`); `refollowed` after the
  indicator, Cover and back, and "Listen from this chapter".
- **Nothing beside the text** (`reader/reader_marker.dart`, locate-by-listening task 6.8). The bar
  that once stood in the start gutter (tasks 3.21 and 6.7) is gone, on every device, with listening on
  or off: the gutter is an empty strip of the same width, so the text does not re-wrap. The reader is
  still told the estimated place (`ReaderMarker`: chapter, block, fraction; `setMarker`), and
  `readerPlaceEnd` is the one rule for where in a block that place is (at least 12 points from the top
  of its content, below the gap above it, at most its end); `viewportFacts` and `placeAt` use it, so
  auto-scroll looks after that place inside a paragraph longer than the page. `ReaderMarkerLabel` gives
  the paragraph the place is in the label "Audio is about here" for screen readers, only for a block
  whose chapter is in memory. It follows the estimate while the reader is free. A very short chapter has
  it at the chapter start.
- **Screen readers.** The indicator keeps its label ("Estimated position, on/off"); the custom action
  "Go to the estimated position" turns following on and lands at the estimate (or lands again when
  already following). While finding the place by listening works there is no indicator: when a scroll or a link
  ends following, "The text no longer follows the audio. Pressing play brings it back." is said, and "The text
  follows the audio again" when play has done so. Nothing moves focus or announces a tick.

## Real-world fixtures and the golden test

`packages/golpo_core/test/fixtures/chapter_matching/real-world/` holds eight chapter lists of
well-known public-domain books: audio titles in the style of LibriVox recordings, text titles in the
style of Project Gutenberg editions. They were written from memory, not fetched, and hold only
titles. Each file has a hand-written `expected` block, which is what a careful person would
say is right. `golden_test.dart` runs `alignChapters` on each and compares every pair, its
confident or uncertain flag, the unmatched text chapters and the summary sentence.

| Fixture | Audio chapters | Text chapters | Matched | To check |
| --- | --- | --- | --- | --- |
| pride-and-prejudice | 63 | 64 | 61 | 0 |
| alices-adventures-in-wonderland | 12 | 15 | 12 | 0 |
| treasure-island | 34 | 42 | 34 | 0 |
| a-tale-of-two-cities | 45 | 50 | 45 | 0 |
| adventures-of-sherlock-holmes | 12 | 15 | 12 | 0 |
| frankenstein | 29 | 31 | 29 | 0 |
| a-christmas-carol | 6 | 8 | 5 | 0 |
| grouped-sections | 4 | 11 | 3 | 3 |

Today the aligner agrees with the expected mapping on every pair of all eight fixtures (205 audio
chapters, 201 matched, 3 of them to check; `_knownDisagreements` in the test is empty). The
unmatched audio chapters are the opening and end credits. Every scenario fixture next to them
(`test/fixtures/chapter_matching/*.json`) passes too. Three real findings were fixed earlier (task
3.27): `stave` as a chapter word, names contained in one another, and ranges. The
`grouped-sections` fixture is marked `knownLimitation`: see the limits below.

The same test file checks determinism (the same input 50 times, other list types, unrelated calls
in between), that the matching code imports nothing from the network, plugin or IO layers, and the
time budgets: 500 by 500 chapters in under 1 second when run alone (8 seconds under `make check`,
which loads the machine; the median of five runs after a warm-up), and 1000 by 1000 in under 8
seconds (30 under the gate).

## Limits

- **One to one only.** One audio chapter that reads several text chapters ("Chapters 1-3" as one
  recording section), or two audio chapters for one text chapter, cannot be expressed. Only the
  first chapter of a group is matched, flagged "to check", and the rest stay unmatched (the
  `grouped-sections` fixture: 3 of 4 matched, 3 to check, 8 unmatched text chapters).
- **Front and back matter** is recognised by English names only. A title the classifier misses is
  treated as a body chapter and can shift or cost a match.
- **Untitled or number-only chapters.** Files with no title are named from the file name.
  Equal numbered titles on both sides match by number; "Chapter" repeated with no number matches by
  rank; titles that carry nothing in common are matched by order only when both sides have the same
  number of body chapters and no number contradicts, otherwise they stay unmatched.
- **Multi-part works.** Part and chapter numbers must both agree where both titles state them.
  A text numbered straight through against audio that restarts at 1 in each part (or the reverse)
  disagrees and is not matched.
- **Abridged audio, different editions.** Chapters missing from one side are skipped at the gap
  penalty, but a different order, merged or split chapters, or a renumbered edition produce
  "to check" rows or no match. An extra chapter on one side that the numbers hide needs one
  correction ("A correction moves the later chapters"). It is noticed only when the titles leave a text
  chapter out and enough chapters follow ("A shift the lengths show"). A renumbered edition with equal names is flagged
  (`kRenumberedScore`, below the threshold).
- **Non-Latin titles.** Words of any script are compared as folded words and digits of other
  scripts are read, but chapter words, number words and matter names are English only. A book in
  another language matches by digits, Roman numerals and shared words, or by order.
- **Size and speed.** Alignment is quadratic in the chapter count. Over 1000 chapters on a side the
  match is by position and entirely "to check". Titles are cut at 512 characters and lists at 5000
  chapters before storing.
- **Known disagreements.** None with the fixtures today. That says nothing about books that are
  not in the fixture set, which was written from memory.
- **No position inside a chapter from matching.** Matching claims chapters only; the summary and the
  review screen never show a timestamp-to-text mapping and nothing is highlighted along with the narration. The
  estimate inside a chapter has its own limits, in "The estimate in plain words".

## Word index

`packages/golpo_core/lib/src/companion/position/word_index.dart` (task 3.16). Inside a matched
chapter the estimate is a fraction of the chapter's **counted words**, so the text is indexed once,
when it is linked, and never parsed when the Text tab opens.

- **What a word is** (`countWords`): a run of letters, digits and combining marks. An apostrophe or
  full stop between letters, and a full stop or comma between digits, joins ("don't", "e.g",
  "1,000"). Hyphens, dashes, underscores and other punctuation separate ("well-known" is two words).
  Han, Hiragana and Katakana characters count one word each; Thai, Lao, Khmer and Myanmar runs one
  word per three characters.
- **What is counted**: paragraphs, headings, quotes, lists, tables and preformatted text. Images and
  rules count zero. Blocks of front or back matter inside a chapter count zero too: a heading that
  `classifyMatter` calls matter (for example a licence) excludes itself and what follows up to the
  next heading of the same or a higher level, and a short "Produced by" or "*** START OF" paragraph
  is excluded. The chapter's own heading never starts such a run. A chapter whose title is matter
  keeps its words and carries `matter` front or back, so the whole-book estimate can leave it out.
- **Every block keeps its place**: excluded and zero-count blocks stay in the array, so block
  indexes equal the model's (and the manifest's) after the block normaliser has split blocks.
- **File**: `Texts/<id>/chapters/words.json`, compact JSON:
  `{"v":1,"cv":<converter version>,"c":[["<chapter id>",<words>,<matter 0|1|2>,[<first word offset of each block>]],...]}`.
  `v` also versions the counting and matter rules: change a rule and bump it.
- **Built** at link time, before the matching hook (`CompanionTextService`), and after every cache
  rebuild (`CompanionTextOpener`, which replaces the whole `chapters/` directory, so a stale index
  cannot survive). `OpenedCompanionText.wordIndex()` loads it, and builds it when it is missing or
  invalid. Chapters are read and counted one at a time; only the offsets are kept. A build failure
  never fails a link: the estimate is unavailable until the next open.
- **Trusted never**: the file is read with a size cap and checked against the cache's manifest
  (format version, converter version, chapter ids and block counts, offsets non-decreasing and not
  past the total). Anything else, including a truncated or oversized file, counts as absent and is
  rebuilt. It is written to a temp file and renamed, so a crash leaves the old file.
- **Use**: `ChapterWordIndex.blockOfWord(word)` (1-based word, binary search) and `blockStarts`.
  Deleting the text folder removes the file with it.

## The estimate in plain words

Once an audio chapter is matched to a text chapter, the Text tab can show roughly where the narrator
is. There is no alignment of sentences to sound and no speech model in the app. The only inputs are:

- the matched text chapter, indexed once into **counted words** (words in body text; front and back
  matter and images count for nothing; `ChapterWordIndex`, see "Word index");
- the audio chapter's duration; and
- the playback position inside that chapter, in media time (playback speed is never an input).

**What it is.** A words-per-second mapping per matched chapter: if the narrator spoke at a constant
pace, the word being read after `t` of a chapter lasting `D` is word `ceil(t / D * counted words)`.
With no corrections that is one straight line from the chapter start (word 0 at 0 s) to its end (all
words at the duration). With **correction points** ("I'm hearing this") the line is bent: the map is
piecewise linear through the chapter start, each point and the chapter end, so the pace is assumed
constant only between two neighbouring anchors. The rule and its integer arithmetic are in
`packages/golpo_core/lib/src/companion/position/position_map.dart`.

**What it assumes.**

- The recording reads the text that is linked, from its first counted word to its last, with nothing
  skipped and nothing added, at a steady pace.
- The chapter start of the audio is where the text chapter starts, and the audio chapter ends where
  the text ends.
- The match is right. A wrong match gives a confident, wrong place; fix it on the review screen
  (changing a chapter's match discards that chapter's corrections only).

**Limits.**

- **Narration pace varies.** Pauses, dramatic readings, dialogue against description and chapters
  read by several voices make the true pace uneven, so the estimated place can be a paragraph or several off
  inside a long chapter. The place is "about here", not a highlight of the spoken word. The error is
  bounded between anchors, and a correction point resets it locally.
- **Spoken intros and outros.** A LibriVox disclaimer or "This is chapter 3, read by ..." shifts every
  later word. One correction point after the intro removes most of it. With listening
  turned on, a pause after the intro can place that point by itself.
- **Front matter and credits.** Front and back matter named in English (title page, contents,
  licence, Project Gutenberg boilerplate) is not counted, so a text's licence does not stretch the
  first chapter. A matter chapter is never given a position. Matter the classifier does not know
  (another language, an unusual heading) is counted as narrated words.
- **Unmatched chapters** (audio with no text, or "No match") get no estimate and no estimated place: the
  reader stays where it is and says "No matching text for this chapter". An uncertain match is
  followed and estimated like a confident one.
- **Texts that differ from the recording.** An abridged recording, a different edition, notes read
  aloud or text that is skipped gives a straight line over the wrong words. Corrections help locally;
  they cannot make a different text agree with the recording.
- **Very short chapters** (under 30 s or under 100 counted words) get no estimate: the reader shows the
  chapter start and nothing scrolls.
- **One-file audiobooks without chapters** get an estimate only when "Estimate position over the whole
  book (rough)" is on for that book (off by default). Drift grows with the length, so corrections matter
  most there.
- **Cost.** The word index is built once when the text is converted; each update is two binary
  searches. Nothing runs on the audio thread.

**The estimated place.** Nothing is drawn for it: no bar or mark beside the text, and no highlight but the short one after play, pause or a tap on the position button. The text
scrolls to it while following. Screen readers read "Audio is about here" on the paragraph it is in,
without an announcement and without moving focus, and the place follows the estimate even while the
reader is free (not following), where it never scrolls the page.

**The follow indicator.** The position button (48 by 48 points) in the top row, beside Contents and
Appearance. While finding the place by listening is on and works, it is not shown and play does its job
(see "What the Text tab shows"); only the red one stays. Its colour and its icon shape say the state, and its tooltip and spoken name say it in words:

| State | Colour | Icon | Name |
| --- | --- | --- | --- |
| following | accent | target | "Estimated position, on" or "Following the audio chapter, on" |
| not following | grey | crossed-out target | "Estimated position, off" |
| audio chapter without a text | error | pin with a cross | "No matching text for this audio chapter" |

"Following the audio chapter" means the reader follows the audio at chapter level but there is
no estimate to place inside the chapter (unmatched, very short, whole-book estimate off, or the index
is not ready). "Estimated position" means an estimate exists; on also scrolls
the page to keep the estimated place in the comfortable zone (see "Auto-scroll"), off leaves the reader still.
With no match the indicator is disabled: a tap or a long press only shows the note "No matching text for
this chapter" again, which was shown for a few seconds when the chapter began. Another chapter can be
chosen in Contents. Constants:
`kFollowingLabel` and `kEstimatedPositionLabel` in
`packages/golpo_core/lib/src/companion/matching/text_follow_controller.dart`.

**The highlight.** The text marks where the audio is for 3 seconds, from when that text is on the page. While
finding the place by listening works, that is the sentence the audio is in after each play and pause for which the
place is sure. Without it a tap on the position button highlights the whole estimated paragraph (turning
following off highlights nothing). Scrolling by hand, a seek, another chapter and leaving the Text tab end it
early; the next play or pause starts it anew. It is a quiet amber background behind the words
(`reader/reader_highlight.dart`): the text does not move, every letter keeps 4.5 to 1, screen readers are told
nothing more, and with reduced motion it does not fade. With very large text a long sentence can begin above the
page.

**Correcting it ("I'm hearing this").** Tap a paragraph in the reader (or use the "Paragraph actions"
screen reader action) and choose **I'm hearing this** while the audio is playing the words of that
paragraph. That stores a correction point: the audio position now and that paragraph's first word. The
sheet also offers **Listen from about here** (seeks the audio to the earliest moment the estimate puts
in that paragraph) and **Clear corrections for this chapter** / **Clear corrections for the whole
book**, each after a confirmation. UI: `app/lib/features/player/text/reader/paragraph_actions.dart`.
The storage rules (replacement of contradicting points, 200 per chapter, when points are discarded)
are in "Correction points".

**What is stored and what is in a backup.** Points live in the table `text_correction_points` of the
library database (no separate file) and survive restarts. The library backup's `companionTexts`
section carries them per audiobook (with the manual matches, the whole-book switch and the reading
position). It does not carry: the text's bytes, the automatic matches, the word index, or any
computed estimate; those are rebuilt from the text file once it is added again. After a restore on
another device the link is "Text file missing" until the file is added again; the points are then
used again unchanged, provided the text converts to the same word counts (a different converter
version discards them). Corrections are discarded when the text is unlinked with Delete file,
replaced or taken by another audiobook, when the audiobook is deleted, or when that audio chapter's
match changes.

## Finding the place by listening

The estimate above is a guess from proportions. On an iPhone, Golpo can check the guess against the
audio itself: it takes a few seconds of the book, has the phone turn them into words, and looks for
those words in the text. When it is sure, the place becomes a correction point and the estimate bends
through it. This is optional and off by default. The decision is in
`openspec/changes/locate-by-listening/` (owner decision of 2026-12-27); the requirements are in its
`specs/locate-by-listening/spec.md` and the behaviour is checked by the scenarios in
`features/locate-by-listening/`.

### The limits, first

- **iPhone, and Android from version 13.** Older Android versions have no switch: they cannot take a file
  for the recognition.
- **On Android it can end for good on a device.** See "The microphone on Android" below.
- **On, but asked first.** The switch "Find the place by listening" is in Settings, Finding your place. It is on unless the
  listener has turned it off, and nothing listens before the listener has said yes to one question (see
  "The one question" below). The switch is not in a backup, because the permission and the language data
  belong to the phone: on a new one the question comes once.
- **Only audio that is on the device.** If the seconds before the position are not downloaded, or the
  file is missing, nothing is recognised.
- **Some MP3 files are left out.** The player's clock must say exactly where in a file it is. In an
  MP3 file with a variable bit rate it does not: the error grows with the length of the file (about
  1.5 seconds at 7 minutes, 11 seconds at an hour on the test Mac). So such a file is used only up to
  7 minutes. A longer one is not used at all, and neither is one without a usable header (there the
  error was 188 seconds in a file of 1000). M4B and M4A files,
  WAV files and MP3 files with a constant bit rate are used at any length. Ogg files (Opus, Vorbis) are not used.
- **Not sure means nothing changes.** Golpo moves nothing on a weak guess. Words that stand in two places
  of the text, music, silence and an announcement that is not in the text all end as "not sure".
- **Found places are in no backup.** They can be found again, like the automatic chapter matches, which
  are not in a backup either. Unlinking the text, replacing it, a new converter version, a changed match
  of the chapter, "Clear corrections" and deleting the audiobook remove them. Unlinking removes them also
  with "Keep file".
- **The listener's own points always win.** An automatic point never changes, moves or deletes one that
  the listener made with "I'm hearing this". Where the two contradict each other, the listener's stays,
  whichever came first, and the automatic one is dropped.

### What it needs

- The switch on, and a yes to Golpo's question or in Settings.
- An iPhone with iOS 16.1 or later, or Android 13 or later, whose system can recognise speech on the
  device itself. The switch
  looks at the languages of the linked texts, and where there is none, at the language of the app. A device that
  cannot do it at all keeps the switch off and says why. A language that the device does not
  know is only a note beside the switch ("it works for books in other languages"): it does not block
  the switch, and in a book in that language nothing is recognised and the position button stays.
- A permission on iOS 16.1 to 18: one system question, asked once after the listener's yes. iOS 26 and later show no permission question. On Android the microphone permission: Golpo first
  explains why, and only after "Continue" Android asks. After a refusal Golpo does not ask again; the
  switch is off and offers the system settings.
- Language data. If the system has none for the language, Golpo asks first and says that the system
  downloads it; nothing is loaded before the listener agrees. Other apps share that data.
- A linked text that can be searched, and a chapter with an estimate: a matched chapter that is long
  enough, or a one-file book with "Estimate position over the whole book (rough)" turned on.
- The audio file of the seconds before the position, complete on the device, in a file that the player
  can time exactly (see the limits).

### The one question

When the text of a book is first shown on a device that can listen to it, Golpo asks under the text: "When you
play or pause, Golpo can find your place in the text by letting this device recognise a few seconds of the
audiobook; the audio stays on this device." with "Turn on" and "Not now". It comes also on iOS 26 and later,
where the system asks nothing.

- **After "Turn on"** follows, in the same place and only where it is needed: on Android the explanation why it
  asks for the microphone, then the system's own question, then the question about language data.
- **After a no** to any of these the switch is off, one line says that Settings can turn it on, and Golpo never
  asks again by itself. A no to the data of a further language, while listening is on already, counts for that
  language only: Golpo remembers it beside the switch (not in a backup), uses the estimate for books in that
  language, keeps listening for the others and says so in one line. Turning the switch off and on in Settings
  forgets these answers.
- **Without an answer** it stays while the player is open. Closing the player or the app is "Not now": the switch
  is stored as off when the question is shown, and as on after a yes.
- **Golpo waits** while Cover shows, while the app is not in front, and while a dialog or a sheet lies over the
  text. It never asks where the device or the language cannot do it, or where the permission was refused before.
- **An earlier choice counts.** Where the switch was on and the permission is there, no question comes. Before
  this question existed, "off" was stored as nothing at all, the same as "never touched", so such a listener
  is asked once.
- **On, but without the permission** (a phone set up from another one, or Android's "only this time"): the
  question comes once more, with the same rules.

Until it has been answered, Settings shows the switch on and says that Golpo will ask. Turning it off there is an answer too.

### The microphone on Android

Android demands the microphone permission for its speech recognition also when that hears a file, and a
recogniser that cannot read a file opens the microphone instead. No app can ask beforehand. So Golpo uses only
the recogniser on the device (`createOnDeviceSpeechRecognizer`) and watches it:

- The audio goes through a small pipe that is first filled with more silence than it can hold. If that has
  not been read within 3 seconds, the recognition is stopped. Usually that is a slow start: the recogniser
  first loads its language model (0.5 seconds on a Samsung tablet). So once changes nothing: after "Find my
  place" the listener reads that it did not work and can try again, and an attempt of Golpo's own says nothing.
  Three times in a row, also with the app closed between, switches listening off on this device. A
  recognition in which the silence was read ends the count; one that was cancelled before that does not.
- Words that arrive although nobody has read the pipe switch listening off at once.
- If any recording starts while the recogniser runs, the recognition is stopped at once. Android does not say
  whose recording it is, so Golpo looks for one second longer. A recording that ends with the recogniser was
  its own, and listening is switched off on this device. One that goes on is another app's, for example the
  keyboard's dictation: the listener reads that, and can try again. Twice in a row counts as the device's.
  A recording that was there before does not count.

So a microphone that Android does not report could be open for up to 3 seconds. The switch text says so.

A switch that was turned off like this stays off and says why, until the app is installed anew. Golpo itself records and stores nothing.

The audio is fed at three times normal speed in steps of 100 ms: faster than that Android loses words. Fifteen
seconds take about 5.3. An empty answer is tried once more at normal speed. The recognition stops when the app
is no longer seen. Android gives no times for the words here, so the end of the window counts as the time of the
last one.

### How it works

1. **Window.** Golpo takes the 15 seconds that end at the current position, measured in the
   book's own time (the playback speed plays no part). The window is cut at the start of the file and at the start of
   the audio chapter, because the end of the chapter before belongs to another text chapter. It reads the file the
   same way the player does, with the same access, and mixes it to one channel. The window is in memory only.
   Automatically it needs at least 8 seconds; on request, 3.
2. **Recognition.** The system turns the window into words on the phone. iOS 26 and later use
   `SpeechTranscriber`, or `DictationTranscriber` on phones where the first is not available. iOS 16.1 to 18 use
   `SFSpeechRecognizer`, and only when the system says it can recognise on the device, always with the
   request set to stay there. A recognition that fails is tried once more, with another of these if one is
   ready. There is no model in the app and no server. The microphone is never used; how Android is held to that is said below.
   The Swift code is in `app/ios/Runner/Listening/`, the Kotlin code in
   `app/android/app/src/main/kotlin/me/nafiulis/golpo/listening/`.
3. **Search.** `packages/golpo_core/lib/src/companion/listening/` looks for the words in the text:
   numbers as digits and as words count alike. It looks around the estimate first, then in the matched chapter, its neighbours and
   the whole text; the farther away, the more words must agree. It answers "sure", with the chapter, the word and the last word that
   agreed, or "not sure". The thresholds were set with synthetic voices and are to be checked with a real
   narrator.
4. **A place.** A sure answer inside the matched chapter becomes an automatic correction point. It ties
   the time of the last agreeing word to that word (the last words of a window are often cut off, so
   the end of the window is not used). At a pause the place is therefore the last word heard, or a few
   words on when the last ones were lost. This holds at a chapter's last word too: the estimate stays
   there while the audio goes on without text (music, or notes under a heading such as "Footnotes",
   which are not counted). Notes that Golpo does not know as notes count as text, so the estimate runs
   through them until the audio chapter ends. The points are in their own table, `text_heard_points`, apart from the listener's.
   The estimate (`ChapterEstimateSource`) uses both kinds. The recognised words are not kept: they
   are not stored, logged, shown or exported. Settings, Finding your place, "Last attempts", shows how many there were, with the
   result, the cause and the format of the audio, until the app closes or the switch is turned off.

### When it listens

Only with the switch on, the app in the foreground, the Text tab showing, and one recognition at a time:

- when the listener **pauses** and the pause has lasted one second;
- when the listener **plays** and it has played for one second;
- when the **Text tab is opened**, also while the book plays.

It does not matter where play or pause was pressed: in Golpo, on a headset or in the system's controls. Pressing
several times quickly listens once, after the last press.

It never listens all the time, in the background or with the screen off. Playing on or pausing does not stop a
recognition that runs, because its seconds stay true, and no second one starts beside it. Leaving the app,
switching it off, seeking and opening another book cancel it and change nothing. A recognition that takes more
than 10 seconds, on Android 25, is cancelled.

### When it does nothing, and why

| Situation | Why |
| --- | --- |
| A correction point of either kind within 60 seconds of audio of the position | The place is already known there: it counts as sure, and is highlighted, without a recognition |
| The sleep timer fades the sound or has paused the book | The listener is asleep |
| Low power mode, or the phone reports that it is hot | Saving power comes first |
| Within 15 seconds of audio of a recognition that was cancelled or found nothing (one that a seek cancelled does not count) | The next window would be mostly the same seconds |
| The chapter has no estimate, or no matching text | There is nothing to correct |
| A file whose clock is not exact | The window would be other audio than what was heard. Asked once per file while the app runs; other files of the book are not affected |

There is no way to listen anyway in these cases; the estimate serves. By hand there is "I'm hearing this". Why a
recognition did not find a place, or could not run, is in Settings, Finding your place, "Last attempts", and only there.

### Another chapter

If the words are found surely in another text chapter than the matched one, Golpo changes no match and
stores no point. It only suggests: one line names that chapter, with "Match this chapter" and "Not now".
"Match this chapter" is an ordinary correction by the listener, with Undo. A suggestion is made only when the words
agree clearly, stand nowhere else in the text, and were not heard within 30 seconds of the ends of the audio
chapter, where its start or end may be a little off. "Not now" is remembered while the player stays open.

### What the Text tab shows

There is no button for listening, and nothing shows that Golpo listens.

- **Play brings the text back.** It turns following on and goes to the estimated place at once, wherever the
  listener had scrolled to and before there is an answer. When nothing is found, listening fails or is left out,
  the text stays there and follows. If the listener scrolls after play, the text stays with them.
- **Pause never moves a text that was scrolled away.** A place found then waits until play is pressed.
- **A place that was found moves the estimate**, and a text that follows goes there. A screen reader hears "Place
  found", once.
- **The sentence is highlighted** for 3 seconds after each play and pause when the place is sure (found just now, or
  known by a point within 60 seconds) and the text follows: the sentence at the place the audio has reached by then,
  of a very long one the lines around the word. On Android the answer takes seconds while the book plays on, so it
  need not be the sentence that was heard. Only opening the Text tab highlights nothing.
- **When no place is found nothing is shown or said.**
- **The position button is not shown** while listening works. It is there with the switch off, where this text or this
  device cannot do it (also while a permission or language data is missing), and in red for an audio chapter
  without a text. While it is not known yet whether listening works, the button is not shown.
- **There is no Undo for a found place.** The next play or pause corrects it, or tap the right paragraph and choose
  "I'm hearing this", which always wins.
- **Questions stay** under the text until they are answered: Golpo's one question with what follows from it, the
  data of a further language, and another chapter. The data is asked about when Golpo would listen and cannot; left
  without an answer, not again while the app runs; after a no, not again until the switch is turned off and on.
  The Undo of a chapter match stays too, for that chapter. Every
  other message goes by itself after 6 seconds (20 with a screen reader), or with a tap on it.
- Where the buttons and the title do not fit in one row (a narrow window, large text), the buttons stand
  above the title. A title that is cut off can be tapped to read all of it.

The code is in `app/lib/features/player/text/listening/` (`listening_bar.dart`, the
words in `listening_text.dart`) and `chrome/` (`reader_top_row.dart`, `passing_message.dart`).

### Privacy

The audio never leaves the device, and the window is deleted from memory after use. The privacy
declarations for both stores and the checks that guard them are in
[platform-config.md](platform-config.md) ("Privacy declarations").

## Position estimate

`packages/golpo_core/lib/src/companion/position/position_map.dart` (task 3.17). `PositionMap` maps an
audio position inside one matched chapter to a counted word and block, and back. It is pure Dart:
its inputs are the matched text chapter's `ChapterWordIndex`, the audio chapter's duration and a
chapter-relative position in milliseconds (media time), so playback speed cannot reach it.

- **Rule**: word = `max(1, ceil(position / duration * counted words))`, 1-based, position clamped to
  `0..duration`. Done with integers (`position * words + duration - 1) ~/ duration`), so there is no
  floating-point drift at 100,000 words over nine hours. The block is `blockOfWord(word)`: always a
  block with counted words; front and back matter and images are never the estimate, and block
  indexes are those of the full block list.
- **Inverse** (`msOfBlock`, for "Listen from about here"): the earliest millisecond whose estimate
  is that block, so the round trip lands in the same block. A block with no counted words maps to
  the start of the next counted block, or the chapter end when none follows.
- **No estimate**: a chapter with 0 counted words, or a zero or unknown duration, gives
  `noEstimate` (`NoEstimateReason`), never word 1. `wordAt`/`blockAt`/`msOfBlock` return 0/-1 then.
- **Cost**: two binary searches, no allocation in `wordAt`, `blockAt`, `msOfBlock`.
- **Anchors**: the map is a list of `(ms, words before)` anchors. `PositionMap.proportional` has the
  chapter start and end; `PositionMap.withCorrections` (task 3.19) adds the chapter's correction points.
  Callers do not change: `wordAt`, `blockAt`, `estimate` and `msOfBlock` binary-search the anchors.
- **Corrections** (`PositionMap.withCorrections(chapter:, durationMs:, points:)`). A stored point
  `(audioMs, word)` becomes the anchor `(audioMs, word)`: "at `audioMs`, `word` words have been
  narrated", so the word at that millisecond is the point's word and the estimated place is in its block (the
  tapped paragraph's first word puts the place in that paragraph, `blockFraction` one word into it).
  Between anchors the offset is linear, with the same integer rule as the proportional map
  (`offset = w0 + ceil((ms - t0) * (w1 - w0) / (t1 - t0))`). Example: 100 paragraphs of 10 words over
  40 minutes, point `20:00 -> word 341` (paragraph 35); at 10:00 the offset is 0 + 600000 * 341 /
  1200000 = 170.5, so word 171; at 30:00 it is 341 + 600000 * 659 / 1200000 = 670.5, so word 671; at
  20:00 exactly it is word 341 (paragraph 35). The inverse of paragraph 35 is the earliest millisecond
  whose word is in it, at or just before 20:00.
- **Sanitising** (the factory never throws): points are sorted by audio position and kept only when
  strictly increasing in both audio and word after the previous kept one and strictly inside the
  chapter: audio in `(0, duration)`, word in `[1, totalWords]`. Duplicates, out-of-range points,
  contradicting points and points that coincide with the chapter start or end are dropped. A point at
  the last word before the audio ends counts: the estimate stays on that word for the rest of the
  audio. With no usable point the map is the proportional map.
- **Very short chapters** (spec "Estimate boundaries and fallbacks"): a chapter under
  `CompanionTextLimits.veryShortChapterMs` (30 s) OR under `veryShortChapterWords` (100 counted
  words) has the reason `NoEstimateReason.veryShort`: no estimated place, no scroll, the reader shows the
  chapter start (`blockAt` is 0, `msOfBlock` is 0, `wordAt` is 0, `estimate` is null). The spec does
  not say whether both limits must hold; either one triggers the rule (the cautious reading).
  `PositionMap.proportional` does not apply it (it is the bare rule); `withCorrections` and
  `buildChapterEstimate` do.
- **Whole-book mode**: a one-file audiobook without chapter metadata (`AudioChapterOrigin.wholeBook`)
  is one audio chapter, index 0, spanning the whole audio. It has no estimate unless the per-book
  switch is on (`WholeBookEstimateStore`, column `companion_texts.whole_book_estimate`, off by
  default). On, the text body is one word space (`BodyWordSpace(WordIndex)`, also
  `WordIndex.bodySpace` / `locateBodyWord`): words are numbered `1..bodyWords` over the chapters that
  are not front or back matter, found by binary search over cumulative chapter totals; blocks of every
  chapter are numbered by one flat index (matter chapters have zero words and are never the
  estimate). `PositionMap` runs unchanged over it; `ChapterEstimate.at` turns the flat block back into
  `(text chapter, block)`. Correction points are keyed like any chapter's, audio chapter `"0"`, with
  `word_offset` the body word and `text_block` the flat block. The very short rule is not applied.
  Turning the switch off removes the estimate only: points are kept and used again when it is turned
  on. The flag lives on the text row, so it follows the text through unlink with Keep file and relink
  to the same audiobook; any other link of the text (another audiobook, or a new text taking the
  link) starts it off (task 1.30), and it is in the `companionTexts` backup entry.
- **The façade**: `buildChapterEstimate(...)` (pure) and `ChapterEstimateSource(db)` (`estimate`,
  `watch`) give a `ChapterEstimate` of kind `proportional`, `corrected`, `startOnly`, `wholeBook` or
  `none` (with a `NoEstimateReason`: `noWords`, `noDuration`, `unmatched`, `noIndex`,
  `wholeBookOff`); `at(ms)` gives a `EstimatedPosition(chapter, block, word, blockFraction)` and
  `msOfBlock(chapter, block)` is the inverse.
- `proportionalWord(position, duration, totalWords)` is the bare proportional rule; the whole-book
  estimate uses the same maths over `BodyWordSpace`.

## Correction points

"I'm hearing this" stores a correction point (`position/correction_points.dart`,
`CorrectionPointStore`). It ties an audio position inside one audio chapter to
a counted word of the matched text chapter.

- **Stored shape** (table `text_correction_points`, no schema change): `book_id`,
  `audio_chapter_id` = the audio chapter's index as a decimal string (`"5"`, the
  key the match rows use), `audio_ms`, `word_offset` = the counted word, 1-based
  (as `PositionEstimate.word`), `text_block` = the block holding it, `created_at`.
  The text chapter is not stored: it is the one the audio chapter is matched to.
  Primary key `(book, chapter, audio_ms)`.
- **Replacement rule.** A point is added only if the set stays strictly
  increasing in audio and in word. A new point removes every point that
  contradicts it (later audio with an earlier or equal word, earlier audio with a
  later or equal word, or the same audio position), in the same transaction;
  repeating the same point changes nothing. Example: points 10:00 -> word 30 and
  20:00 -> word 60, new point 15:00 -> word 70: the 20:00 point goes, leaving
  10:00 -> 30 and 15:00 -> 70. Input is clamped to `[0, duration]` and
  `[1, totalWords]`; a chapter without words or duration refuses.
- **Cap**: 200 points per chapter (`CompanionTextLimits.maxCorrectionPointsPerChapter`),
  the oldest goes first.
- **Reading** (`pointsFor`, `watch`): sorted, strictly monotonic, empty when the
  book has no linked text. Task 3.19 turns them into anchors `(ms, word - 1)`
  between `(0, 0)` and `(duration, totalWords)`, dropping any that coincide with
  those ends.
- **Automatic points** found by listening are not stored here: they have their own table and are
  described in "Finding the place by listening". They never change these, and "Clear corrections"
  removes both kinds and counts both.
- **Discarded** when: that audio chapter's match changes (manual edit, "No match",
  a chapter that moved with a correction or lost its text to another, reset, or
  a re-match where its titles or text changed; Undo on the review screen brings
  them back); unlink with Delete file; another text takes the link; the
  text file is deleted; the audiobook is deleted; the text's converter version
  changes (word offsets may shift); `clearChapter` / `clearBook`.
  **Kept** when: other chapters' matches change; unlink with Keep file (restored
  by relinking the same text to the same audiobook, hidden meanwhile).
- **Backup**: the `companionTexts` section lists `corrections` per audiobook. An
  older backup without points imports cleanly. On restore, points with a chapter
  id that is not an index, negative or absurd values, or word 0 are dropped; the
  rest of a chapter is made strictly monotonic with the same rule (newest wins)
  and capped; a chapter that already has points here keeps them.

## Checking it by hand on a device

The automated tests (`app/test/features/player/text/estimate_journey_test.dart` and the
`@chapter-matching` scenarios) use hand-computed values; only a device tells you whether the estimate
feels right on a real recording. The steps name the position button, so switch "Find the place by listening"
off for them; with it on, play does the same (step 3) and only the red button shows (step 7). Use a book with a linked text and chapter matches (the owner's
LibriVox test book and its Gutenberg text work). This has not been run on a device for this page.

1. Open the book, switch to **Text**, and check the card on the book says "N of M audio chapters
   matched". The position button in the top row is in the accent colour and nothing is drawn in the margin.
2. Play. Nothing is drawn beside the text; the page follows the audio. After a minute the paragraph in the
   middle band of the screen should sit within a few paragraphs of what you hear, and the page
   should scroll only when the estimated place leaves that band, at most every 2 seconds.
3. Scroll by hand: the position button turns grey and the page stops moving. Tap it: the page lands
   at the estimated place, follows again, and that paragraph is highlighted for 3 seconds.
4. Seek far ahead and back in the scrubber: the page goes to the new place once, without bouncing.
5. Tap the paragraph you are hearing, choose **I'm hearing this**. The page goes to that
   paragraph. Seek to the chapter's start and to its end: the place stays correct at both ends and is
   proportional between. Close and reopen the app: the correction is kept.
6. Tap another paragraph and choose **Listen from about here**: the audio seeks near it.
7. Go to a chapter with no text (credits): "No matching text for this chapter" shows for a few seconds, the
   position button is red, and nothing scrolls. Turn on reduced motion in the system settings: scrolling is instant.
8. Choose **Clear corrections for this chapter**, confirm, and check the page returns to the
   proportional place.

If the page is always late or early by the same amount in one chapter, that is a spoken intro: add
one correction after it. If it is far off in every chapter, the text probably differs from the recording.

## Tests and features

- Feature files: `features/chapter-matching/` (`@domain` and `@widget`; the widget copies are
  generated into `app/test/bdd/features/` by `tools/bdd/sync-features.sh`).
- Domain steps: `packages/golpo_core/test/steps/chapter_matching_steps.dart`; widget steps:
  `app/test/steps/`.
- Unit tests: `packages/golpo_core/test/companion/matching/` (`normalise_test.dart`,
  `matter_test.dart`, `align_test.dart`, `follow_test.dart`, `persist_test.dart`,
  `audio_chapters_test.dart`, `manual_shift_test.dart`, `length_shift_test.dart` with numbers of three
  real books, `golden_test.dart`); correction points:
  `packages/golpo_core/test/companion/position/corrections_test.dart`; fixtures in
  `packages/golpo_core/test/fixtures/chapter_matching/` (see its `README.md`).
- Position estimate: `packages/golpo_core/test/companion/position/` and the widget tests under
  `app/test/features/player/text/` (the journey in `estimate_journey_test.dart`).
- Run everything with `make bdd`.
