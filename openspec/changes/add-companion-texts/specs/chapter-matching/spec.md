# Spec Delta

## Purpose

Defines how the chapters of a companion text are matched to the chapters of an audiobook, how the user can correct the match, how the Text tab follows the audio at chapter level, and how it estimates and scrolls to a position inside a matched chapter by proportion of words, optionally refined by user correction points. There is no sentence-level alignment and no speech model in the app. Automatic correction points found with the speech recognition of the device are specified in `locate-by-listening`.

## ADDED Requirements

### Requirement: Chapters are matched; positions inside them are only estimates
Text and audio SHALL be matched at chapter level: each audio chapter maps to at most one text chapter. Inside a matched chapter the system MAY show only an estimated position (see "Estimated position inside a chapter"). It MUST NOT highlight words along with the narration, claim sentence-level alignment, or ship a speech model. The optional recognition by the device itself is specified in `locate-by-listening`.

#### Scenario: Playback inside a chapter
- **GIVEN** audio chapter 3 is matched to text chapter 3 and the text is following
- **WHEN** the audio advances ten minutes within chapter 3
- **THEN** the reader scrolls so the estimated paragraph stays in view and no sentence or word is highlighted

#### Scenario: No alignment claims
- **WHEN** the match summary and the correction screen are displayed
- **THEN** they mention chapters only and no timestamp-to-text mapping is shown

### Requirement: Automatic matching on link
When a text is linked, and when audio chapters or the text change, the system SHALL compute a match without user action. It SHALL compare normalised titles (case, diacritics, punctuation, the words "chapter", "part" and "book", numerals written as digits, words or Roman numerals), then ordinal numbers, then document order, and SHALL prefer a consistent monotonic order over isolated title coincidences.

#### Scenario: Matching by title
- **GIVEN** audio chapters "Chapter 1" to "Chapter 24" and text chapters "CHAPTER I." to "CHAPTER XXIV."
- **WHEN** the text is linked
- **THEN** each audio chapter is matched to the text chapter with the same number

#### Scenario: Matching by order
- **GIVEN** audio chapters titled "Track 01" to "Track 12" and 12 text chapters with unrelated titles
- **WHEN** the text is linked
- **THEN** chapters are matched in order and the summary notes that matching used order only

#### Scenario: Different numbering styles
- **GIVEN** audio chapter "Chapter Twelve" and text chapter "XII. The Storm"
- **WHEN** matching runs
- **THEN** they are matched

#### Scenario: Matching is deterministic
- **WHEN** matching runs twice on the same inputs
- **THEN** the results are identical

### Requirement: Front and back matter tolerance
Text chapters recognised as front or back matter (title page, contents, preface, foreword, dedication, copyright, licence, appendix, notes, "About this edition") and audio chapters such as "Opening credits", "End credits" or "Introduction by the reader" SHALL be excluded from ordinal alignment and matched only when titles agree.

#### Scenario: Gutenberg licence ignored
- **GIVEN** a Gutenberg text with a header, 27 chapters and a licence section, and an audiobook with 27 chapters plus "Opening Credits"
- **WHEN** matching runs
- **THEN** the 27 audio chapters match the 27 text chapters and the opening credits and licence stay unmatched

#### Scenario: Preface present in both
- **GIVEN** the audiobook has a chapter "Preface" and the text has a chapter "Preface"
- **WHEN** matching runs
- **THEN** those two are matched by title

### Requirement: Match summary and confidence
The system SHALL summarise the result as "N of M audio chapters matched" and SHALL classify each match as confident or uncertain. When fewer than all audio chapters are matched, or any match is uncertain, the card SHALL say so and offer "Review chapter matches".

#### Scenario: Full match
- **WHEN** all 24 audio chapters are matched confidently
- **THEN** the card and the correction screen show "24 of 24 audio chapters matched"

#### Scenario: Partial match
- **WHEN** 20 of 24 audio chapters are matched and 3 matches are uncertain
- **THEN** the summary reads "20 of 24 audio chapters matched, 3 to check" with a "Review chapter matches" action

#### Scenario: Summary is read by screen readers
- **WHEN** a screen reader focuses the summary
- **THEN** it reads the whole sentence including the number to check

### Requirement: Manual correction screen
"Review chapter matches" SHALL open a screen listing every audio chapter with its matched text chapter or "Not matched". The user SHALL be able to change a row by choosing a text chapter from the text's contents (or "No match"), SHALL see uncertain rows highlighted, and SHALL be able to reset all rows to the automatic result. Edits SHALL be saved as manual and persist.

#### Scenario: Correct a mismatch
- **WHEN** the user sets audio chapter 5 to text chapter 6 and returns
- **THEN** the pair is saved as manual and the summary updates

#### Scenario: Set no match
- **WHEN** the user chooses "No match" for the "Opening credits" row
- **THEN** that chapter is unmatched and stays unmatched on re-matching

#### Scenario: Reset to automatic
- **WHEN** the user taps "Reset to automatic" and confirms
- **THEN** all manual edits are discarded and the automatic match is restored

#### Scenario: Correction screen is accessible
- **WHEN** a screen reader user edits a row
- **THEN** each row announces "Audio chapter 5, Chapter 5, matched to text chapter, Chapter 5" and the picker is operable without drag gestures at 44 pt targets

### Requirement: A correction moves the later chapters
When the user corrects the match of one audio chapter, the automatic matches after it SHALL move with it at once, up to the next audio chapter the user corrected, so that an audiobook that only counts on ("Chapter 6" is really chapter 5.5 or an interlude) needs one correction. The moved chapters SHALL follow in order. A bare number that disagrees ("Chapter 7", "7", "VII", "Track 07") SHALL NOT stop them; a chapter whose real name matches SHALL keep its text chapter, and the order SHALL go on from it. Front and back matter, credits and part headings SHALL take no part. A chapter that finds no free text chapter SHALL have no match. A correction that agrees with the automatic match, and "No match", SHALL move nothing. Chapters before the corrected one SHALL NOT change, except one that would break the order or use the same text chapter, which SHALL have no match. The same titles and the same corrections SHALL always give the same matches, also after a re-match and after a restored backup. The screen SHALL say how many later chapters moved and SHALL offer Undo, which restores every match, whether it was the user's own, and the correction points the change discarded. Undo SHALL have no time limit while the screen is open. Matches of a book corrected before this rule existed SHALL stay until its chapters or corrections change.

#### Scenario: Half chapter
- **GIVEN** an audiobook with "Chapter 1" to "Chapter 9" and a text with chapters 1 to 5, 5.5 and 6 to 8
- **WHEN** the user matches audio "Chapter 6" to text "Chapter 5.5"
- **THEN** audio "Chapter 7", "Chapter 8" and "Chapter 9" are matched to text "Chapter 6", "Chapter 7" and "Chapter 8"

#### Scenario: A real name keeps its chapter
- **GIVEN** an audiobook and a text that both have a chapter named "The Storm" after a half chapter
- **WHEN** the user matches the audio chapter that is really the half chapter
- **THEN** "The Storm" keeps its text chapter and the chapters around it move

#### Scenario: Up to the next corrected chapter
- **GIVEN** the user corrected audio chapter 8 by hand
- **WHEN** the user corrects audio chapter 4
- **THEN** only audio chapters 5, 6 and 7 move

#### Scenario: Moved chapters survive re-matching
- **GIVEN** a correction moved the later chapters
- **WHEN** the audiobook is matched again from the start
- **THEN** every chapter has the same match as before

#### Scenario: Undo gives everything back
- **GIVEN** a later chapter has correction points
- **WHEN** a correction moves that chapter and the user undoes it
- **THEN** all matches and the correction points are as they were

#### Scenario: Message and Undo
- **WHEN** the user corrects audio chapter 12 of 24 and the later chapters move
- **THEN** the screen says "11 later chapters moved too" until the user taps Undo, and the old matches are back

#### Scenario: Undo with a screen reader
- **WHEN** a screen reader user corrects a chapter
- **THEN** the number of moved chapters is announced and the changed row offers the action "Undo this change" without a time limit

### Requirement: A shift the chapter lengths show is suggested
When the chapter titles leave a text chapter without audio before later matches, the app SHALL compare the lengths of the matched audio chapters with the word counts of their text chapters, and SHALL suggest one correction when they fit clearly better with the audio counting on from that text chapter (the gap check of `docs/chapter-length-study.md`, with its limits). It SHALL NOT move any match by itself. It SHALL suggest nothing for a book with fewer than 8 matched chapters, a title that is a range, a match set by the user, an audio chapter of unknown length, or a text without stored word counts. The card and the review screen SHALL show the suggestion as one line that names the audio chapter, with one action that applies it and one that leaves the matches as they are. Applying it SHALL be an ordinary correction of that chapter: the later chapters move with it and Undo takes it back. A refusal SHALL be remembered for that text, also after a restart; a newly linked text SHALL start without it. The comparison SHALL run off the UI thread, after the matches are shown, and SHALL NOT delay opening a text.

#### Scenario: A half chapter is found
- **GIVEN** an audiobook that counts on where its text has a chapter 5.5
- **WHEN** the lengths are compared
- **THEN** a correction from audio chapter 6 is suggested and no match has changed

#### Scenario: An interlude is found
- **GIVEN** an audiobook that counts an interlude as its chapter 14
- **WHEN** the lengths are compared
- **THEN** a correction from audio chapter 14 is suggested and no match has changed

#### Scenario: A correct book is left alone
- **GIVEN** an audiobook whose numbers are right and a text with an interlude that is not read aloud
- **WHEN** the lengths are compared
- **THEN** no correction is suggested and no match has changed

#### Scenario: Books that say too little are skipped
- **GIVEN** shifted audiobooks with only 7 matched chapters, a range as a title, a match set by the user, a file of unknown length, and a text without word counts
- **WHEN** the lengths of each are compared
- **THEN** no correction is suggested for any of them

#### Scenario: Accepting and Undo
- **GIVEN** an audiobook that counts on where its text has a chapter 5.5
- **WHEN** the user accepts the suggested correction
- **THEN** every later chapter has moved, and Undo gives the old matches back

#### Scenario: A refusal is remembered for the text
- **GIVEN** a suggested correction
- **WHEN** the user refuses it
- **THEN** it is not suggested again after a restart, and it is suggested again for a newly linked text

#### Scenario: The line on the card and on the review screen
- **WHEN** the chapter lengths of a linked text suggest a correction from audio chapter 6
- **THEN** the card and the review screen say "From audio chapter 6 on, the text seems to be one chapter off." and no match has moved

#### Scenario: Accepting on the card
- **WHEN** the user accepts the suggested correction on the card
- **THEN** the card says how many later chapters moved, and Undo there gives the old matches back

#### Scenario: Leaving it
- **WHEN** the user leaves the suggested correction
- **THEN** the line is gone from the card and the review screen and no match has moved

#### Scenario: The suggestion with a screen reader and large text
- **WHEN** a screen reader user meets the suggested correction with text at 200% on a screen 320 points wide
- **THEN** the sentence is read before two buttons that name their action, each at least 44 points in size

### Requirement: Manual choices survive re-matching
When matching reruns because the text, the audio chapters or the audiobook's metadata changed, manual rows SHALL be kept where both chapters still exist, and dropped with a notice where they do not. A replaced text SHALL start without manual rows.

#### Scenario: Audio chapters edited
- **GIVEN** the user corrected chapter 5
- **WHEN** the book's chapter list is re-read with the same 24 chapters
- **THEN** the correction remains

#### Scenario: Chapter removed
- **WHEN** a manually matched text chapter no longer exists after a text replacement
- **THEN** its row is cleared and a notice states how many manual matches were dropped

### Requirement: Text tab follows the audio chapter
The Text tab SHALL by default follow the audio chapter: when playback enters a new audio chapter that has a match, the reader SHALL move to the matched text chapter at the estimated position, unless following is off. A follow indicator SHALL be visible while following, named "Following the audio chapter" when no estimate exists, otherwise "Estimated position". While `locate-by-listening` works, the indicator is not shown.

#### Scenario: Audio advances to the next chapter
- **GIVEN** the Text tab is following and chapter 3 ends
- **WHEN** playback enters chapter 4
- **THEN** the reader shows the start of text chapter 4 (the estimated paragraph after a seek into the middle of a chapter) and announces the change politely

#### Scenario: Opening the Text tab
- **GIVEN** playback is in chapter 7 and the reader is following
- **WHEN** the Text tab opens
- **THEN** it shows the estimated paragraph of text chapter 7 (its start when no estimate exists), unless a reading position was saved while the user was last reading in that same chapter and following was not active

#### Scenario: Indicator visible
- **WHEN** the reader is following
- **THEN** its icon says so by shape and accent colour, and its spoken name is "Following the audio chapter" or "Estimated position"

#### Scenario: Playback paused
- **GIVEN** playback is paused
- **WHEN** the user seeks to another audio chapter
- **THEN** the reader follows to the matched chapter

### Requirement: Leaving follow mode
Scrolling the text by hand, choosing a chapter from the text contents, or following a link to another chapter SHALL stop following. The text SHALL then stay where the user left it, including when the audio enters another chapter. The "Estimated position" indicator SHALL remain visible in its off state. While `locate-by-listening` works, the indicator is not shown and play turns following on.

#### Scenario: Navigate to another chapter
- **WHEN** the user picks chapter 10 in the text contents while audio is in chapter 4
- **THEN** the reader shows chapter 10 and the "Estimated position" indicator is shown as off

#### Scenario: Scroll within the chapter
- **WHEN** the user scrolls within text chapter 4 while audio is in chapter 4
- **THEN** following stops, the text stays where the user scrolled and the indicator is shown as off

#### Scenario: Following stays off across chapter changes
- **GIVEN** the reader is not following
- **WHEN** audio enters chapter 5
- **THEN** the reader does not move

### Requirement: Listen from this chapter
When the reader shows a text chapter that is matched to an audio chapter other than the one playing, it SHALL offer "Listen from this chapter". Activating it SHALL seek playback to the start of that audio chapter, resume following and keep the current play or pause state.

#### Scenario: Jump audio to the text
- **GIVEN** audio is in chapter 4 and the reader shows text chapter 10 matched to audio chapter 10
- **WHEN** the user taps "Listen from this chapter"
- **THEN** playback seeks to the start of audio chapter 10 and the reader resumes following

#### Scenario: Not offered when already there
- **WHEN** the reader shows the chapter matched to the playing audio chapter
- **THEN** the action is not shown

#### Scenario: Unmatched text chapter
- **WHEN** the reader shows a text chapter with no audio match
- **THEN** the action is not shown and a note says "No matching audio chapter"

### Requirement: Turning follow back on
The "Estimated position" indicator SHALL be a toggle. Tapping it while off SHALL move the reader to the estimated paragraph (the chapter start when no estimate exists) and resume following. Switching from the Text tab to Cover and back SHALL also resume following. If the playing chapter has no match the indicator SHALL be disabled, in the error colour, and be named "No matching text for this audio chapter". While `locate-by-listening` works, the indicator is not shown and play does this instead.

#### Scenario: Tap the indicator
- **GIVEN** the reader is in text chapter 10, not following, and audio is in chapter 4
- **WHEN** the user taps "Estimated position"
- **THEN** the reader shows text chapter 4 at the estimated paragraph and the indicator is shown as on

#### Scenario: Cover and back to Text
- **GIVEN** the reader is not following
- **WHEN** the user switches to Cover and then back to Text
- **THEN** the reader shows the estimated paragraph and following is on

#### Scenario: Tap the indicator while following
- **GIVEN** the reader is following
- **WHEN** the user taps "Estimated position"
- **THEN** following turns off and the text stays where it is

#### Scenario: Audio chapter without text
- **GIVEN** audio is in "Opening credits" with no match
- **WHEN** the reader is open
- **THEN** the indicator is disabled with the explanatory label

### Requirement: Unmatched chapters
Audio chapters without a match SHALL leave the reader where it is and show the note "No matching text for this chapter" for a few seconds; the indicator SHALL keep saying it, and a long press or a tap on it SHALL show the note again. Text chapters without an audio match SHALL remain readable. Unmatched chapters SHALL never be hidden from either list.

#### Scenario: Entering an unmatched audio chapter
- **GIVEN** the reader is following in chapter 3
- **WHEN** playback enters an unmatched audio chapter
- **THEN** the reader keeps showing chapter 3 and shows the note

#### Scenario: Unmatched text chapter is readable
- **WHEN** the user opens a text chapter with no audio match
- **THEN** it opens normally

### Requirement: Audiobooks without chapter metadata
When an audiobook has no chapter metadata, its files SHALL act as chapters if there are several. A one-file audiobook without chapters SHALL get no estimate by default; the card SHALL say "This audiobook has no chapters" and offer an opt-in switch "Estimate position over the whole book (rough)", off by default and remembered per book. When on, the book is treated as one chapter spanning the text body (front and back matter excluded). Free reading SHALL always work.

#### Scenario: Files as chapters
- **GIVEN** an audiobook of 12 MP3 files without chapter metadata and a 12-chapter text
- **WHEN** the text is linked
- **THEN** files are treated as chapters and matched in order

#### Scenario: Single file, no chapters
- **GIVEN** a one-file audiobook without chapters and a 27-chapter text
- **WHEN** the text is linked
- **THEN** the card shows the no-chapters message with the whole-book estimate switch off, and the reader has no estimated place and does not auto-scroll

#### Scenario: Opting in to the whole-book estimate
- **GIVEN** a one-file audiobook without chapters and a linked text
- **WHEN** the user turns on "Estimate position over the whole book (rough)"
- **THEN** the reader follows by whole-book word proportion with an estimated place, and the choice is still on after restart

#### Scenario: The position button follows the whole-book estimate
- **GIVEN** a one-file audiobook without chapters whose stored match list is one row without a text chapter, and the whole-book estimate is on
- **WHEN** the reader shows the position button
- **THEN** the button is enabled and says "Estimated position", can turn following off and on, and shows no "No matching text" note; with the switch off, or for a chapter without a match in a book with chapters, it says there is no matching text as before

#### Scenario: Opting out again
- **GIVEN** the whole-book estimate is on
- **WHEN** the user turns it off
- **THEN** the estimated place and auto-scroll stop and stored correction points are kept for later

#### Scenario: Whole-book estimate can be corrected
- **GIVEN** a one-file audiobook without chapters with the whole-book estimate on and far off
- **WHEN** the user taps a paragraph and chooses "I'm hearing this"
- **THEN** the estimate interpolates through that correction point

### Requirement: Matching is local, fast and testable
Matching SHALL run on the device without network access, finish within 1 second for 500 audio chapters against 500 text chapters, run off the UI isolate, and be covered by golden fixtures of real-world titles (numbered, titled, Roman numeral, parts and chapters, collections of stories).

#### Scenario: Offline matching
- **GIVEN** airplane mode
- **WHEN** a text is linked from the device
- **THEN** matching completes and the summary is shown

#### Scenario: Large book
- **WHEN** 500 audio chapters are matched against 500 text chapters
- **THEN** matching completes within 1 second in the performance test

### Requirement: Estimated position inside a chapter
Within a matched chapter, the system SHALL map the audio fraction (position in the chapter divided by the chapter's duration) to the same fraction of the chapter's text counted in words, not paragraphs or characters. Words in front or back matter inside a text chapter that chapter matching excludes SHALL NOT be counted. The mapping SHALL depend on position only, never on playback speed.

#### Scenario: Halfway through the audio
- **GIVEN** a matched chapter of 4,000 counted words
- **WHEN** the audio is exactly halfway through the chapter
- **THEN** the estimate is the paragraph containing word 2,000

#### Scenario: Playback speed does not matter
- **GIVEN** the audio is at 50 percent of the chapter at 1.0x
- **WHEN** the speed is changed to 2.0x at the same position
- **THEN** the estimated paragraph does not change

#### Scenario: Excluded front matter is not counted
- **GIVEN** a text chapter begins with 300 words of recognised front matter followed by 3,700 words of story
- **WHEN** the audio is at 50 percent of its chapter
- **THEN** the estimate is the paragraph containing story word 1,850

### Requirement: Cheap recomputation from a link-time index
Word offsets per paragraph and chapter SHALL be indexed once when the text is linked and stored with the link, and rebuilt with the converted cache. Recomputing the estimate SHALL take constant or logarithmic time per position update, run off the audio path, and have no measurable effect on audio playback.

#### Scenario: Index built at link time
- **WHEN** a text is linked
- **THEN** the word-offset index exists before the Text tab first opens and no parsing happens on open

#### Scenario: Index rebuilt after cache loss
- **WHEN** the converted cache is rebuilt from the stored file
- **THEN** the index is rebuilt with it and the estimate gives the same results as before

#### Scenario: Audio is unaffected
- **WHEN** a 100,000-word chapter plays with the Text tab open in the performance test
- **THEN** each recomputation stays within 1 millisecond and audio output shows no underruns or position drift

### Requirement: Auto-scroll while following
While following, the Text tab SHALL keep the estimated place in view by smooth, infrequent scrolling, also inside a paragraph that is longer than the page. It SHALL use a dead band so small estimate changes do not scroll, SHALL never scroll backwards for a backward seek smaller than that dead band, and SHALL jump rather than animate when reduced motion is on. It SHALL work in portrait and landscape.

#### Scenario: Smooth and infrequent
- **GIVEN** the reader is following and the estimated paragraph is inside the comfortable zone
- **WHEN** the audio advances a few seconds
- **THEN** the reader does not scroll

#### Scenario: Paragraph leaves the comfortable zone
- **WHEN** the estimated paragraph moves below the comfortable zone
- **THEN** the reader scrolls once with a short ease so that paragraph sits near the upper third of the text area

#### Scenario: Paragraph longer than the page
- **GIVEN** the reader is following in a paragraph that is longer than the page
- **WHEN** the audio is read through that paragraph
- **THEN** the estimated place stays on the page

#### Scenario: Tiny backward seek
- **WHEN** the user seeks back 5 seconds and the estimated paragraph is still in view
- **THEN** the reader does not scroll

#### Scenario: Reduced motion
- **GIVEN** the system asks for reduced motion
- **WHEN** auto-scroll is needed
- **THEN** the reader moves without animation and with the same dead band

#### Scenario: Landscape
- **GIVEN** the Text tab is following in landscape
- **WHEN** the audio advances
- **THEN** auto-scroll behaves as in portrait

### Requirement: Estimated place and follow indicator
The Text tab SHALL NOT draw anything beside the text for the estimated place (no bar, mark or triangle), on any device and with listening on or off. The only highlight is the one after a tap on the indicator, and with `locate-by-listening` the one after play and pause. It follows the audio by scrolling (see "Auto-scroll while following"), and screen readers SHALL read "Audio is about here" on the estimated paragraph. The indicator SHALL be an icon button in the top row with the spoken name "Estimated position": accent while following, grey while not, error colour without a matching text, each with its own icon shape. While `locate-by-listening` works, the indicator is not shown.

#### Scenario: Nothing is drawn beside the paragraph
- **WHEN** the estimated paragraph is on screen
- **THEN** nothing is drawn in the margin beside it and the paragraph text is not highlighted

#### Scenario: Estimated paragraph label
- **WHEN** a screen reader focuses the estimated paragraph
- **THEN** it reads "Audio is about here"

#### Scenario: Estimate off screen
- **GIVEN** the user scrolled far from the estimate
- **WHEN** the estimated paragraph is out of view
- **THEN** the "Estimated position" indicator is shown as off

### Requirement: A tap on the indicator shows the paragraph
When a tap on the indicator turns following on, the estimated paragraph SHALL be highlighted for 3 seconds from when it is on the page. Turning following off SHALL highlight nothing. Nothing SHALL be highlighted without a tap. How it looks and what ends it early is specified in `locate-by-listening`, which highlights the sentence that was heard.

#### Scenario: The paragraph after a tap
- **GIVEN** following is off
- **WHEN** the user taps "Estimated position" and the text is there
- **THEN** the estimated paragraph is highlighted, and 3 seconds later it is not

#### Scenario: Nothing is highlighted when following ends
- **GIVEN** the reader is following
- **WHEN** the user taps "Estimated position"
- **THEN** nothing on the page is highlighted

### Requirement: Nothing is drawn beside the text
The Text tab SHALL draw nothing beside the text while the audio plays, pauses or is moved: the estimated place SHALL be followed only by the text scrolling to it, also inside a paragraph that is longer than the page. A new paragraph being estimated, a corrected place and a faster playback speed SHALL change where the text scrolls to, never what is drawn.

#### Scenario: Nothing is drawn as the paragraph is read
- **GIVEN** the reader is following and the audio plays in the middle of a paragraph
- **WHEN** the audio plays on inside the paragraph
- **THEN** nothing is drawn beside the text

#### Scenario: The text follows at twice the speed
- **GIVEN** the reader is following and the audio plays in the middle of a paragraph
- **WHEN** the listener doubles the playback speed
- **THEN** the estimated place moves twice as fast and nothing is drawn beside the text

#### Scenario: Nothing is drawn on pause
- **GIVEN** the reader is following and the audio plays in the middle of a paragraph
- **WHEN** the listener pauses in the middle of the paragraph
- **THEN** the estimated place stands still and nothing is drawn beside the text

#### Scenario: The text follows into the next paragraph
- **GIVEN** the reader is following and the audio plays in the middle of a paragraph
- **WHEN** the audio plays on into the next paragraph
- **THEN** the next paragraph is the estimated one and nothing is drawn beside the text

### Requirement: Manual scroll turns following off
Scrolling by hand SHALL turn following off and stop auto-scroll; the estimated place SHALL keep tracking the audio. Auto-scroll SHALL resume only when the user turns following back on (see "Turning follow back on"), never on its own when the audio changes chapter.

#### Scenario: User scrolls
- **GIVEN** the reader is following
- **WHEN** the user drags the text
- **THEN** auto-scroll stops, the estimated place keeps tracking the audio and the indicator is shown as off

#### Scenario: Resume
- **GIVEN** following is off
- **WHEN** the user taps "Estimated position"
- **THEN** the reader scrolls to the estimated paragraph and auto-scroll resumes

#### Scenario: Chapter change after manual scroll
- **GIVEN** the user scrolled by hand inside chapter 4
- **WHEN** the audio enters chapter 5
- **THEN** the reader does not move and following stays off

### Requirement: Correction points ("I'm hearing this")
Tapping a paragraph SHALL offer "I'm hearing this", which stores a correction point (audio position, text position) for that book and chapter. The estimate SHALL be piecewise linear in words between chapter start, correction points and chapter end. A point at the last counted word SHALL count like any other: the estimate SHALL stay on that word from there to the chapter end. Positions MUST stay monotonic: a new point SHALL replace earlier points that it contradicts.

#### Scenario: Add a point
- **GIVEN** the estimate puts the audio at paragraph 20 while the narrator is reading paragraph 35
- **WHEN** the user taps paragraph 35 and chooses "I'm hearing this"
- **THEN** the estimated place moves to paragraph 35 and later positions interpolate from there to the chapter end

#### Scenario: Contradicting point replaces earlier points
- **GIVEN** points exist at audio 10:00 to paragraph 30 and audio 20:00 to paragraph 60
- **WHEN** the user marks audio 15:00 as paragraph 70
- **THEN** the 20:00 point is replaced and the points remain increasing in both audio and text

#### Scenario: Paragraph actions need no long-press
- **WHEN** the user taps a paragraph
- **THEN** the paragraph actions open without a long-press and text selection and link taps still work

### Requirement: Correction points are durable and clearable
Correction points SHALL persist across restarts and SHALL be included in library backup. They SHALL be discarded when the text is unlinked or replaced. When a chapter match is edited, only the points of chapters whose own match changed SHALL be discarded; points of every other chapter SHALL be kept. The user SHALL be able to clear the corrections of one chapter or of the whole book after a confirmation.

#### Scenario: Survive restart
- **GIVEN** a chapter has two correction points
- **WHEN** the app is force-quit and reopened
- **THEN** the estimate still uses both points

#### Scenario: Included in backup
- **WHEN** a backup is exported and restored with the text file reattached
- **THEN** the correction points are restored

#### Scenario: Discarded on match change
- **WHEN** the user changes audio chapter 5 to match a different text chapter
- **THEN** the correction points of chapter 5 are removed

#### Scenario: Untouched chapters keep their points
- **GIVEN** chapters 3 and 5 each have correction points
- **WHEN** the user changes only the match of audio chapter 5
- **THEN** the correction points of chapter 3 are unchanged

#### Scenario: Clear corrections
- **WHEN** the user chooses "Clear corrections" for this book and confirms
- **THEN** all its points are removed and the estimate falls back to pure proportion

### Requirement: Listen from about here
Tapping a paragraph SHALL also offer "Listen from about here", which seeks the audio to the estimated time of that paragraph using the inverse of the estimate (including correction points). Playback SHALL continue in its current play or pause state and following SHALL resume.

#### Scenario: Seek from the text
- **GIVEN** audio is paused in chapter 4 and the reader shows paragraph 50 of its matched chapter
- **WHEN** the user taps it and chooses "Listen from about here"
- **THEN** the audio position moves to the estimated time of paragraph 50 and playback stays paused

#### Scenario: Round trip
- **WHEN** the user seeks to the estimated time of a paragraph
- **THEN** the estimate then returns the same paragraph

#### Scenario: Unmatched text chapter offers no listen action
- **WHEN** the reader shows a text chapter with no audio match
- **THEN** "Listen from about here" is not offered

### Requirement: Estimate boundaries and fallbacks
Unmatched chapters and audiobooks without chapter metadata (other than the one-file case above) SHALL get no auto-scroll and no estimated place. Very short chapters (under 30 seconds or 100 words) SHALL use the chapter start without scrolling. Seeking SHALL update the estimate at once. Pausing or a sleep timer SHALL leave the estimated place where it is. Remote outputs (Cast, AirPlay) SHALL behave identically because only position is used.

#### Scenario: Unmatched chapter
- **WHEN** the audio is in an unmatched chapter
- **THEN** there is no estimated place, no auto-scroll and the existing note is shown

#### Scenario: Very short chapter
- **GIVEN** a matched chapter of 20 seconds
- **WHEN** it plays
- **THEN** the reader shows its start and does not scroll within it

#### Scenario: Pause and sleep timer
- **WHEN** playback pauses or the sleep timer fires
- **THEN** the estimated place stays at the last estimated paragraph

#### Scenario: Casting
- **GIVEN** playback is on a Cast speaker
- **WHEN** the audio advances
- **THEN** the estimated place and auto-scroll behave as on the phone speaker

### Requirement: Accessibility of the estimate
Screen reader users SHALL be able to jump to the estimated paragraph with the "Estimated position" toggle action rather than having focus moved automatically. The paragraph actions SHALL be reachable as screen reader actions and have 44 by 44 point targets. System text scaling and reader font size changes SHALL NOT change the estimate, because it is based on word offsets. While `locate-by-listening` works, the indicator is not shown and play does this instead.

#### Scenario: Jump by action
- **GIVEN** a screen reader is focused on the Text tab and the audio advances
- **WHEN** the estimate moves
- **THEN** focus does not move and the "Estimated position" toggle action moves focus to the estimated paragraph

#### Scenario: Paragraph actions by screen reader
- **WHEN** a screen reader focuses a paragraph
- **THEN** "I'm hearing this" and "Listen from about here" are available as custom actions

#### Scenario: Text scaling
- **GIVEN** the estimated paragraph is paragraph 35
- **WHEN** system text size changes to 200 percent
- **THEN** the estimate is still paragraph 35 and it is brought into view
