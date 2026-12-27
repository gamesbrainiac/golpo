# Study: can chapter lengths reveal a shifted chapter match?

Task 3.30 of `openspec/changes/add-companion-texts/tasks.md` (27 December 2026). A study only: nothing
in the app changed. How matching works today is in [chapter-matching.md](chapter-matching.md). Task 3.31
built "The smallest useful design" below: see "A shift the lengths show" there.

## The question

Many audiobooks just count on while the text has a chapter 5.5 or an interlude, so every later match is
one off. Today the user corrects one chapter and the later ones move with it. Can Golpo find the shift by
itself, by comparing how long each audio chapter lasts with how many words each text chapter has? Speech
recognition was ruled out beforehand (on the day of this study; the owner decided on 2026-12-27 to allow the optional help of the phone's own recognition, see [chapter-matching.md](chapter-matching.md), "Finding the place by listening").

## Recommendation

**For, as a suggestion the user accepts with one tap. Against moving chapters silently.**

- The signal is strong. In a correctly matched LibriVox book the length of a chapter follows its word
  count within about 5 percent (median over 172 recordings).
- In the case the owner asked about (the numbers skip a text chapter such as 5.5), one simple comparison
  found **86 percent** of the artificial shifts in the held-out books, always at the right chapter, and
  wrongly flagged **none** of the correct ones.
- No correct book was moved at the proposed limits. But the held-out half is only 35 different works, so
  this shows no more than "probably under 9 percent of works"; it cannot show "practically never". All
  recordings are LibriVox and all shifts are artificial. That is enough for a question the user can
  refuse, not for a silent change.

## Books

- **Audio**: chapter titles, durations and readers from the LibriVox API. No audio was downloaded.
- **Text**: the HTML edition LibriVox names as its source, from the Project Gutenberg rsync mirror (the
  Gutenberg website itself does not allow automated access). Words were counted per chapter with nearly
  the rule the app uses.
- **Ground truth**: a pair was kept when both sides have the same number of chapters and at least 90
  percent of the titles agree in number or name, in order. Lengths played no part in this choice. One book
  (the Italian Alice) was paired by hand: names on one side, "Capitolo I" to "XII" on the other.
- **Result**: 172 recordings of 70 works, 5,054 chapters, about 1,485 hours; 9 to 86 chapters per book;
  65 recordings have several readers. Four are not in English (German, Dutch, Spanish, Italian).
- **Two halves**: works, not recordings, were divided, so all versions and translations of a work are on
  one side. 35 works (88 recordings) for tuning, 35 works (84 recordings) held out. All books are listed at
  the end.

## Artificial shifts

Each was placed near the start, in the middle and near the end of every book.

| Shift | What was done |
| --- | --- |
| Hidden chapter, usual length | A real chapter lost its number in the text, like 5.5; the audio counts on |
| Hidden interlude, short | A new chapter of 12 to 40 percent of the usual length on both sides, unnumbered in the text |
| Text chapter dropped | The audio has a chapter the text lacks |
| Text chapter added | The text has a numbered chapter that is not read |
| Text chapter split, or two merged | One audio chapter for two text chapters, or the reverse |
| Two chapters in one section | Two audio chapters joined, as LibriVox often does |
| Two or three of these in one book | Kinds and places at random |

The **correct** cases, which must be left alone: the books as they are; pieces of 8, 12 and 20 chapters;
and books with an extra unnumbered text chapter that is not read aloud, where the numbers are right.

## Methods

All use one idea. The book has one reading pace, the median of words per second after 20 seconds are taken
off each chapter for the spoken intro. The *misfit* of a pair is how far (as a logarithm) the duration is
from what the words predict. It is divided by the usual spread in that book, taken as at least 10 percent,
and capped at 5 so one odd chapter cannot decide. The **gain** of a shift is the total misfit of today's
matches minus that of the shifted ones.

1. **One break**: tries every chapter and shifts of one or two, and takes the best.
2. **Search**: a dynamic programme that may shift up to three chapters either way, several times. Every
   change costs 6 points per step.
3. **Gap check**: looks only where the titles already leave a text chapter without audio before later
   matches, and asks one question: does counting on from that chapter fit better than the numbers? There
   is no place to search for.

A result counts only when the spread is at most 25 percent. The limits were chosen on the tuning half. The
gap check was corrected once after the first held-out run. An unknown extra audio section at the end had
given it free points, with false gains up to 9.7. Now only chapters that have a match today count. Its
limit of 8 comes from the tuning half, where the largest false gain was then 6.3.

## Results on the held-out half

"Right" means that afterwards at most one chapter of the book is matched wrongly.

| Method and limit | Correct cases wrongly moved | Shifts found | Found and right | Missed | Made worse |
| --- | --- | --- | --- | --- | --- |
| One break, gain over 10 | 0 of 1,003 | 69% | 62% | 31% | 1 of 3,800 |
| Search, over 10 | 0 of 1,003 | 70% | 66% | 30% | 0 of 3,800 |
| Search, over 6 | 0 of 1,003 | 78% | 73% | 22% | 6 of 3,800 |
| **Gap check, over 8** (hidden chapters only) | **0 of 336** | **86%** | **86%** | **14%** | **0 of 1,008** |

The gap check also left alone all 1,008 cases of a harder kind: an unread text chapter plus an unknown extra
audio section at the end (largest false gain 5.4).

The 1,003 correct cases are pieces and variants of the same 84 recordings of 35 works, so they are not 1,003
independent proofs. Counted by work, zero errors in 35 allows a true rate of up to about 9 percent (95
percent confidence).

### What it depends on

Shifts found and right, one shift per book:

| | Search, over 10 | Gap check, over 8 |
| --- | --- | --- |
| Up to 15 chapters | 29% | 56% |
| 16 to 25 | 67% | 90% |
| 26 to 40 | 74% | 93% |
| More than 40 | 89% | 100% |
| Shift near the start | 89% | 97% |
| In the middle | 83% | 93% |
| Near the end | 29% | 70% |
| One reader | 71% | 91% |
| Several readers | 61% | 80% |

- **Number of chapters** matters most: what counts is how many chapters follow the shift. A shift near the
  end is often missed, but then few chapters are wrong.
- **Variation in length**: when all chapters are about equally long there is nothing to compare. The search
  found 24 percent in the most even books and 74 to 78 percent in the uneven ones.
- **Several readers**: paces differ, so the median spread is 10 percent instead of 4. This costs finds. It
  caused no wrong move.
- **Kind of shift**, for the search: 81 percent for short interludes and 60 to 71 percent for the other
  single shifts. With two shifts in a book 60 percent, with three 46 percent.

### Less tidy recordings

Random variation was added to every duration, as a stand-in for expressive reading, music or another
edition. The gap check at a limit of 8 found 82 percent with 10 percent added, 56 percent with 20 and 13
percent with 30, with no false alarm in the harder correct cases. It goes quiet rather than wrong. Only at
45 percent did the search wrongly flag a correct case (1 of 506, at a limit of 6).

Two checks with real books, using the search and books from both halves:

- **Another edition or translation** with the same chapters (an English recording against the Italian text,
  for example): 29 pairs, none flagged.
- **15 books whose sections do not match the chapters** (mostly "Chapters 1-3" as one section): 14 left alone,
  **1 wrongly flagged**: The Invisible Man, gain 7.8. Its titles were right. Such books must be skipped.

## Moving by itself, or only asking

| | Moves by itself | Asks "please check from here" |
| --- | --- | --- |
| When right | The user does nothing | One tap |
| When wrong | A correct book is broken, perhaps unnoticed | One needless question |
| Evidence needed | Practically no wrong moves, over hundreds of works | Few enough wrong questions |
| Evidence here | None seen in 70 works, one kind of recording | Enough |

At a limit of 6 instead of 10 the search points within two chapters of the right place in 76 percent of
cases instead of 69. Those extra finds are small; the gap check gives more, and names the exact chapter.

## The smallest useful design

1. After matching, run the **gap check** only. Skip the book when it has fewer than 8 matched chapters, a
   title that is a range ("Chapters 1-3"), a manual row, or no known durations.
2. When the gain is over **8** and the spread at most **25 percent**, show one line on the match card and the
   review screen: "From audio chapter 6 the lengths fit better one chapter earlier. Check?"
3. One tap applies it as an ordinary correction of that chapter. The existing rule moves the later chapters,
   and the existing Undo takes it back. A refusal is remembered for that text.
4. Leave out the general search. It finds less, needs more explaining, and can come later if users report
   shifts that leave no gap in the titles.

**The app already has the data.** Durations: `AudioChapter.start` and `end` (`audio_chapters.dart`), null when
unknown. Words per chapter: stored in `words.json` when a text is linked, before matching runs, and read
through `OpenedCompanionText.wordIndex()`. Ranges: `TitleOrdinal.rangeEnd`. No new dependency, no audio
analysis and no second reading of the text. Remembering a refusal needs one new stored value. The check itself
is a few passes over the chapter list.

Before ever moving chapters silently: count in real use, on the device only, how often the suggestion is
refused.

## Limits of this study

- **All shifts are artificial.** No real recording with a hidden interlude and a known answer was found.
- **Only LibriVox.** Commercial audiobooks (music, sound effects, abridged versions, no spoken intro) were not
  measured; the added variation only imitates them.
- **Few languages**: four recordings that are not in English. French is missing, because the download of the
  last texts was stopped and not resumed.
- **Selection**: mostly well-known novels whose titles agree. Untidy books were left out because their right
  answer is not known, and those are where a wrong move is likeliest.
- **The gap check's correction** was made after a first look at the held-out half, so its numbers are slightly
  less independent than the search's.
- **The app's own code was not run.** Today's matches were taken as "number to number". Text chapters came from
  HTML headings, not from the app's EPUB converter.
- The scripts are not in the repository; the methods section has all their constants.

## The books

### Tuning half

| Text | Gutenberg | Chapters | LibriVox recordings (* several readers) |
| --- | --- | --- | --- |
| Adventures of Huckleberry Finn | [76](https://www.gutenberg.org/ebooks/76) | 42 or 43 | [59](https://librivox.org/the-adventures-of-huckleberry-finn-by-mark-twain/), [1135](https://librivox.org/the-adventures-of-huckleberry-finn-by-mark-twain-version-2/), [2374](https://librivox.org/the-adventures-of-huckleberry-finn-version-3/)*, [3216](https://librivox.org/adventures-of-huckleberry-finn-by-mark-twain/), [9632](https://librivox.org/the-adventures-of-huckleberry-finn-version-5-dramatic-reading-by-mark-twain/), [9807](https://librivox.org/the-adventures-of-huckleberry-finn-version-6-by-mark-twain/), [13587](https://librivox.org/the-adventures-of-huckleberry-finn-version-7-by-mark-twain/)* |
| Age of Innocence | [541](https://www.gutenberg.org/ebooks/541) | 34 | [679](https://librivox.org/the-age-of-innocence-by-edith-wharton/) |
| Anne of Green Gables | [45](https://www.gutenberg.org/ebooks/45) | 38 | [146](https://librivox.org/anne-of-green-gables-by-lucy-maud-montgomery/)*, [318](https://librivox.org/anne-of-green-gables-by-lucy-maud-montgomery-4/), [372](https://librivox.org/anne-of-green-gables-by-lucy-maud-montgomery-2/), [1168](https://librivox.org/anne-of-green-gables-by-lucy-maud-montgomery-3/), [2759](https://librivox.org/anne-of-green-gables-version-5-by-lucy-maud-montgomery/)*, [5009](https://librivox.org/anne-of-green-gables-dramatic-reading-by-lucy-maud-montgomery/), [7406](https://librivox.org/anne-of-green-gables-version-6-by-lucy-maud-montgomery/), [10750](https://librivox.org/anne-of-green-gables-7-by-lucy-maud-montgomery/)*, [22540](https://librivox.org/anne-of-green-gables-by-lucy-maud-montgomery-8/)*, [22570](https://librivox.org/anne-of-green-gables-version-9-by-lucy-maud-montgomery/) |
| Dracula | [345](https://www.gutenberg.org/ebooks/345) | 27 | [271](https://librivox.org/dracula-by-bram-stoker/)*, [4091](https://librivox.org/dracula-version-2-by-bram-stoker/)*, [10747](https://librivox.org/dracula-by-bram-stoker-2/), [12966](https://librivox.org/dracula-version-4-by-bram-stoker/) |
| Enchanted April | [16389](https://www.gutenberg.org/ebooks/16389) | 22 | [780](https://librivox.org/the-enchanted-april-by-elizabeth-von-arnim/), [9631](https://librivox.org/the-enchanted-april-version-2-by-elizabeth-von-arnim/), [19592](https://librivox.org/the-enchanted-april-version-3-by-elizabeth-von-arnim/) |
| Ethan Frome | [4517](https://www.gutenberg.org/ebooks/4517) | 9 | [1826](https://librivox.org/ethan-frome-by-edith-wharton/) |
| Heidi | [20781](https://www.gutenberg.org/ebooks/20781) | 23 | [6638](https://librivox.org/heidi-dramatic-reading-by-johanna-spyri/)*, [14233](https://librivox.org/heidi-version-3-by-johanna-spyri/) |
| Hound of the Baskervilles | [2852](https://www.gutenberg.org/ebooks/2852) | 15 | [901](https://librivox.org/the-hound-of-the-baskervilles-by-arthur-conan-doyle/), [6068](https://librivox.org/the-hound-of-the-baskervilles-version-2-by-sir-arthur-conan-doyle/), [6936](https://librivox.org/the-hound-of-the-baskervilles-version-4-by-sir-arthur-conan-doyle/), [7225](https://librivox.org/the-hound-of-the-baskervilles-version-3-by-sir-arthur-conan-doyle/)* |
| Hound of the Baskervilles | [3070](https://www.gutenberg.org/ebooks/3070) | 15 | [6557](https://librivox.org/the-hound-of-the-baskervilles-dramatic-reading-by-sir-arthur-conan-doyle/)*, [18493](https://librivox.org/the-hound-of-the-baskervilles-by-sir-arthur-conan-doyle-6/) |
| Innocence of Father Brown | [204](https://www.gutenberg.org/ebooks/204) | 12 | [424](https://librivox.org/the-innocence-of-father-brown-by-g-k-chesterton/) |
| Ivanhoe NL (Dutch) | [26564](https://www.gutenberg.org/ebooks/26564) | 45 | [6330](https://librivox.org/ivanhoe-nl-by-sir-walter-scott/) |
| Jane Eyre | [1260](https://www.gutenberg.org/ebooks/1260) | 38 | [133](https://librivox.org/jane-eyre-by-charlotte-bront/)* |
| Kidnapped | [421](https://www.gutenberg.org/ebooks/421) | 30 | [2317](https://librivox.org/kidnapped-by-robert-louis-stevenson/) |
| Little Princess | [146](https://www.gutenberg.org/ebooks/146) | 18 | [175](https://librivox.org/a-little-princess-by-frances-hodgson-burnett/) |
| Lost World | [139](https://www.gutenberg.org/ebooks/139) | 16 | [323](https://librivox.org/the-lost-world/)*, [1512](https://librivox.org/the-lost-world-by-sir-arthur-conan-doyle/) |
| Madame Bovary | [2413](https://www.gutenberg.org/ebooks/2413) | 35 | [1655](https://librivox.org/madame-bovary-by-gustave-flaubert/)*, [17229](https://librivox.org/madame-bovary-ver2-by-gustave-flaubert/) |
| Marvelous Land of Oz | [54](https://www.gutenberg.org/ebooks/54) | 25 | [355](https://librivox.org/the-marvelous-land-of-oz-by-l-frank-baum/) |
| My Ántonia | [19810](https://www.gutenberg.org/ebooks/19810) | 45 | [1592](https://librivox.org/my-antonia-by-willa-cather/)* |
| Oliver Twist | [730](https://www.gutenberg.org/ebooks/730) | 53 | [578](https://librivox.org/oliver-twist-by-charles-dickens/)* |
| Peter Pan | [16](https://www.gutenberg.org/ebooks/16) | 17 | [747](https://librivox.org/peter-pan-version-2/)*, [816](https://librivox.org/peter-pan-by-j-m-barrie)*, [8060](https://librivox.org/peter-pan-dramatic-reading-by-j-m-barrie/)*, [11993](https://librivox.org/peter-pan-version-4-by-j-m-barrie/), [16565](https://librivox.org/peter-pan-by-j-m-barrie-5/) |
| Phantom of the Opera | [175](https://www.gutenberg.org/ebooks/175) | 27 | [652](https://librivox.org/the-phantom-of-the-opera-by-gaston-leroux/)* |
| Pinocchio | [16865](https://www.gutenberg.org/ebooks/16865) | 36 | [8105](https://librivox.org/pinocchio-by-carlo-collodi/) |
| Pollyanna | [1450](https://www.gutenberg.org/ebooks/1450) | 32 | [991](https://librivox.org/pollyanna-by-eleanor-h-porter/), [6829](https://librivox.org/pollyanna-by-eleanor-h-porter-2/), [7249](https://librivox.org/pollyanna-dramatic-version-by-eleanor-h-porter/)*, [11704](https://librivox.org/pollyanna-version-4-by-eleanor-h-porter/) |
| Princess of Mars | [62](https://www.gutenberg.org/ebooks/62) | 28 | [205](https://librivox.org/a-princess-of-mars-by-edgar-rice-burroughs/)*, [6891](https://librivox.org/a-princess-of-mars-by-edgar-rice-burroughs-3/), [17597](https://librivox.org/a-princess-of-mars-version-4-by-edgar-rice-burroughs/) |
| Prisoner of Zenda | [95](https://www.gutenberg.org/ebooks/95) | 22 | [523](https://librivox.org/the-prisoner-of-zenda-by-anthony-hope/) |
| Sea Wolf | [1074](https://www.gutenberg.org/ebooks/1074) | 39 | [3106](https://librivox.org/the-sea-wolf-by-jack-london/) |
| Sense and Sensibility | [161](https://www.gutenberg.org/ebooks/161) | 49 | [620](https://librivox.org/sense-and-sensibility-by-jane-austen/)*, [1848](https://librivox.org/sense-and-sensibility-by-jane-austen-version-02/), [2637](https://librivox.org/sense-and-sensibility-version-03-by-jane-austen/), [4358](https://librivox.org/sense-and-sensibility-by-jane-austen-version-4/), [5897](https://librivox.org/sense-and-sensibility-dramatic-reading-by-jane-austen/)* |
| Sign of the Four | [2097](https://www.gutenberg.org/ebooks/2097) | 12 | [966](https://librivox.org/the-sign-of-the-four-by-sir-arthur-conan-doyle) |
| Silas Marner | [550](https://www.gutenberg.org/ebooks/550) | 21 | [278](https://librivox.org/silas-marner-by-george-eliot/) |
| Three Men in a Boat (To Say Nothing of the Dog) | [308](https://www.gutenberg.org/ebooks/308) | 19 | [654](https://librivox.org/three-men-in-a-boat-by-jerome-k-jerome/)*, [4794](https://librivox.org/three-men-in-a-boat-version-2-by-jerome-k-jerome/)*, [8870](https://librivox.org/three-men-in-a-boat-to-say-nothing-of-the-dog-version-3-by-jerome-k-jerome/) |
| Through the Looking-Glass | [12](https://www.gutenberg.org/ebooks/12) | 9 | [443](https://librivox.org/through-the-looking-glass-by-lewis-carroll/)* |
| Valley of Fear | [3289](https://www.gutenberg.org/ebooks/3289) | 15 | [3664](https://librivox.org/the-valley-of-fear-by-sir-arthur-conan-doyle/) |
| Voyage to Arcturus | [1329](https://www.gutenberg.org/ebooks/1329) | 21 | [5269](https://librivox.org/a-voyage-to-arcturus-by-david-lindsay/) |
| War of the Worlds | [36](https://www.gutenberg.org/ebooks/36) | 27 | [436](https://librivox.org/the-war-of-the-worlds-by-h-g-wells-group/)*, [552](https://librivox.org/war-of-the-worlds-solo-by-h-g-wells/), [12359](https://librivox.org/the-war-of-the-worlds-version-3-by-h-g-wells/), [14075](https://librivox.org/the-war-of-the-worlds-version-4-by-h-g-wells/), [16093](https://librivox.org/the-war-of-the-worlds-by-h-g-wells/) |
| White Fang | [910](https://www.gutenberg.org/ebooks/910) | 25 | [556](https://librivox.org/white-fang-by-jack-london/)* |
| Wind in the Willows | [289](https://www.gutenberg.org/ebooks/289) | 12 | [94](https://librivox.org/the-wind-in-the-willows-by-kenneth-grahame-2/)*, [439](https://librivox.org/the-wind-in-the-willows-by-kenneth-grahame/), [1035](https://librivox.org/the-wind-in-the-willows-by-kenneth-grahame-solo/), [5530](https://librivox.org/the-wind-in-the-willows-by-kenneth-grahame-4/)*, [17101](https://librivox.org/the-wind-in-the-willows-by-kenneth-grahame-7/)* |
| Wind in the Willows | [27805](https://www.gutenberg.org/ebooks/27805) | 12 | [7304](https://librivox.org/the-wind-in-the-willows-by-kenneth-grahame-3/), [17052](https://librivox.org/the-wind-in-the-willows-by-kenneth-grahame-5/) |

### Held-out half

| Text | Gutenberg | Chapters | LibriVox recordings (* several readers) |
| --- | --- | --- | --- |
| Adventures of Tom Sawyer | [74](https://www.gutenberg.org/ebooks/74) | 35 | [7545](https://librivox.org/the-adventures-of-tom-sawyer-dramatic-reading-by-mark-twain/)*, [13432](https://librivox.org/the-adventures-of-tom-sawyer-version-3-by-mark-twain/)* |
| Alice's Abenteuer im Wunderland (German) | [19778](https://www.gutenberg.org/ebooks/19778) | 12 | [3643](https://librivox.org/alices-abenteuer-im-wunderland-von-lewis-carroll/)* |
| Alice's Adventures in Wonderland | [11](https://www.gutenberg.org/ebooks/11) | 12 | [200](https://librivox.org/alices-adventures-in-wonderland-by-lewis-carroll/)*, [900](https://librivox.org/alices-adventures-in-wonderland-by-lewis-carroll-3/), [4139](https://librivox.org/alices-adventures-in-wonderland-by-lewis-carroll-4/), [4511](https://librivox.org/alices-adventures-in-wonderland-dramatic-reading-by-lewis-carroll/)* |
| Anne of Avonlea | [47](https://www.gutenberg.org/ebooks/47) | 30 | [145](https://librivox.org/anne-of-avonlea-by-lucy-maud-montgomery/)* |
| Around the World in Eighty Days | [103](https://www.gutenberg.org/ebooks/103) | 37 | [714](https://librivox.org/around-the-world-in-80-days-by-jules-verne/), [1989](https://librivox.org/around-the-world-in-80-days-by-jules-verne-2/), [3666](https://librivox.org/around-the-world-in-eighty-days-by-jules-verne-2/), [9611](https://librivox.org/around-the-world-in-eighty-days-version-5-dramatic-reading-by-jules-verne/)* |
| Avventure d'Alice nel Paese delle Meraviglie (Italian) | [28371](https://www.gutenberg.org/ebooks/28371) | 12 | [8906](https://librivox.org/le-avventure-dalice-nel-paese-delle-meraviglie-by-lewis-carroll/)* |
| Candide | [19942](https://www.gutenberg.org/ebooks/19942) | 30 | [761](https://librivox.org/candide01/)*, [801](https://librivox.org/candide-by-voltaire/), [12995](https://librivox.org/candide-by-voltaire-3/) |
| Emma | [158](https://www.gutenberg.org/ebooks/158) | 55 | [86](https://librivox.org/emma-by-jane-austen-solo/), [1936](https://librivox.org/emma-by-jane-austen/), [2457](https://librivox.org/emma-version-4-by-jane-austen/)*, [2497](https://librivox.org/emma-by-jane-austen-2/), [3359](https://librivox.org/emma-version-3-by-jane-austen/), [6733](https://librivox.org/emma-dramatic-reading-by-jane-austen/)*, [6866](https://librivox.org/emma-version-6-by-jane-austen/) |
| Far from the Madding Crowd | [107](https://www.gutenberg.org/ebooks/107) | 57 | [1079](https://librivox.org/far-from-the-madding-crowd-by-thomas-hardy/)* |
| First Men in the Moon | [1013](https://www.gutenberg.org/ebooks/1013) | 26 | [1430](https://librivox.org/the-first-men-in-the-moon-by-hg-wells/) |
| Gods of Mars | [64](https://www.gutenberg.org/ebooks/64) | 22 | [382](https://librivox.org/the-gods-of-mars-by-edgar-rice-burroughs/) |
| Great Expectations | [1400](https://www.gutenberg.org/ebooks/1400) | 59 | [2591](https://librivox.org/great-expectations-by-charles-dickens/) |
| House of the Seven Gables | [77](https://www.gutenberg.org/ebooks/77) | 22 | [2961](https://librivox.org/the-house-of-the-seven-gables-by-nathaniel-hawthorne/) |
| Howards End | [2891](https://www.gutenberg.org/ebooks/2891) | 44 | [1049](https://librivox.org/howards-end-by-e-m-forster) |
| Island of Doctor Moreau | [159](https://www.gutenberg.org/ebooks/159) | 22 | [597](https://librivox.org/the-island-of-dr-moreau-by-hg-wells/)* |
| King Solomon's Mines | [2166](https://www.gutenberg.org/ebooks/2166) | 20 | [544](https://librivox.org/king-solomons-mines-by-haggard/) |
| Marianela (Spanish) | [17340](https://www.gutenberg.org/ebooks/17340) | 22 | [16285](https://librivox.org/marianela-by-benito-perez-galdos/) |
| Middlemarch | [145](https://www.gutenberg.org/ebooks/145) | 86 | [788](https://librivox.org/middlemarch-by-george-eliot/)* |
| Northanger Abbey | [121](https://www.gutenberg.org/ebooks/121) | 31 | [219](https://librivox.org/northanger-abbey-by-jane-austen/)*, [1855](https://librivox.org/northanger-abbey-by-jane-austen-2/), [8889](https://librivox.org/northanger-abbey-dramatic-reading-by-jane-austen/), [10326](https://librivox.org/northanger-abbey-version-4-by-jane-austen/), [19663](https://librivox.org/northanger-abbey-version-5-by-jane-austen/)* |
| Persuasion | [105](https://www.gutenberg.org/ebooks/105) | 24 | [661](https://librivox.org/persuasion-by-jane-austen/)*, [1673](https://librivox.org/persuasion-by-jane-austen-2/), [2077](https://librivox.org/persuasion-by-jane-austen-3/), [2977](https://librivox.org/persuasion-version-5-by-jane-austen/), [7965](https://librivox.org/persuasion-dramatic-reading-by-jane-austen/)* |
| Picture Of Dorian Gray (1891 Version) | [174](https://www.gutenberg.org/ebooks/174) | 21 | [6124](https://librivox.org/the-picture-of-dorian-gray-1891-version-by-oscar-wilde/) |
| Picture of Dorian Gray | [4078](https://www.gutenberg.org/ebooks/4078) | 13 | [365](https://librivox.org/the-picture-of-dorian-gray-by-oscar-wilde/) |
| Pride and Prejudice | [1342](https://www.gutenberg.org/ebooks/1342) | 61 | [1480](https://librivox.org/pride-and-prejudice-by-jane-austen-2/), [4023](https://librivox.org/pride-and-prejudice-solo-version-3-by-jane-austen/), [5349](https://librivox.org/pride-and-prejudice-by-jane-austen-3/)* |
| Railway Children | [1874](https://www.gutenberg.org/ebooks/1874) | 14 | [599](https://librivox.org/railway-children-by-e-nesbit/) |
| Room with a View | [2641](https://www.gutenberg.org/ebooks/2641) | 20 | [938](https://librivox.org/a-room-with-a-view-by-em-forster/), [5307](https://librivox.org/a-room-with-a-view-version-2-by-e-m-forster/), [7582](https://librivox.org/a-room-with-a-view-dramatic-reading-by-e-m-forster/)* |
| Scarlet Letter | [33](https://www.gutenberg.org/ebooks/33) | 25 | [952](https://librivox.org/the-scarlet-letter-by-nathaniel-hawthorne/)*, [9288](https://librivox.org/the-scarlet-letter-by-nathaniel-hawthorne-2/) |
| Scarlet Pimpernel | [60](https://www.gutenberg.org/ebooks/60) | 31 | [957](https://librivox.org/the-scarlet-pimpernel-by-baroness-emmuska-orczy/), [1180](https://librivox.org/the-scarlet-pimpernel-by-baroness-emmuska-orczy-2/)*, [6984](https://librivox.org/the-scarlet-pimpernel-version-2-by-baroness-emmuska-orczy/)*, [22355](https://librivox.org/the-scarlet-pimpernel-version-4-by-baroness-emma-orczy/) |
| Secret Garden | [113](https://www.gutenberg.org/ebooks/113) | 27 | [56](https://librivox.org/the-secret-garden-by-frances-hodgson-burnett/), [2694](https://librivox.org/the-secret-garden-by-frances-hodgson-burnett-version-2/), [5235](https://librivox.org/the-secret-garden-by-frances-hodgson-burnett-2/) |
| Secret Garden | [17396](https://www.gutenberg.org/ebooks/17396) | 27 | [7059](https://librivox.org/the-secret-garden-dramatic-reading-by-burnett-frances-hodgson/)* |
| Study in Scarlet | [244](https://www.gutenberg.org/ebooks/244) | 14 | [1172](https://librivox.org/a-study-in-scarlet-by-sir-arthur-conan-doyle-2/)*, [2452](https://librivox.org/a-study-in-scarlet-by-sir-arthur-conan-doyle/), [6287](https://librivox.org/a-study-in-scarlet-version-3-by-sir-arthur-conan-doyle/), [8602](https://librivox.org/a-study-in-scarlet-by-sir-arthur-conan-doyle-version-5/), [9379](https://librivox.org/a-study-in-scarlet-version-6-by-sir-arthur-conan-doyle/), [16599](https://librivox.org/a-study-in-scarlet-version-7-dramatic-reading-by-sir-arthur-conan-doyle/)*, [18192](https://librivox.org/a-study-in-scarlet-version-8-by-sir-arthur-conan-doyle/)* |
| Tale of Two Cities | [98](https://www.gutenberg.org/ebooks/98) | 45 | [510](https://librivox.org/a-tale-of-two-cities-by-charles-dickens/)* |
| Tarzan of the Apes | [78](https://www.gutenberg.org/ebooks/78) | 28 | [1303](https://librivox.org/tarzan-of-the-apes/) |
| Thirty-nine Steps | [558](https://www.gutenberg.org/ebooks/558) | 10 | [2258](https://librivox.org/the-thirty-nine-steps-by-john-buchan/) |
| Time Machine | [35](https://www.gutenberg.org/ebooks/35) | 17 | [13949](https://librivox.org/the-time-machine-version-6-by-h-g-wells/)*, [16604](https://librivox.org/the-time-machine-version-7-by-h-g-wells/) |
| Treasure Island | [120](https://www.gutenberg.org/ebooks/120) | 34 | [6889](https://librivox.org/treasure-island-dramatic-reading-by-robert-louis-stevenson/)*, [7996](https://librivox.org/treasure-island-version-4-by-robert-louis-stevenson/), [10043](https://librivox.org/treasure-island-by-robert-louis-stevenson-5/) |
| Turn of the Screw | [209](https://www.gutenberg.org/ebooks/209) | 24 | [431](https://librivox.org/the-turn-of-the-screw-by-henry-james/) |
| Voyages of Doctor Dolittle | [1154](https://www.gutenberg.org/ebooks/1154) | 60 | [624](https://librivox.org/the-voyages-of-doctor-dolittle-by-hugh-lofting/)*, [8140](https://librivox.org/the-voyages-of-doctor-dolittle-by-hugh-lofting-2/) |
| Wonderful Wizard of Oz | [55](https://www.gutenberg.org/ebooks/55) | 24 | [332](https://librivox.org/the-wonderful-wizard-of-oz/) |
| Wuthering Heights | [768](https://www.gutenberg.org/ebooks/768) | 34 | [911](https://librivox.org/wuthering-heights-by-emily-bronte/)*, [2994](https://librivox.org/wuthering-heights-by-emily-bronte-2/), [6943](https://librivox.org/wuthering-heights-dramatic-reading-by-emily-bronte/)* |
