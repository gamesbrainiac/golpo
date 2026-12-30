# Spec Delta

## Purpose

Defines how Golpo finds the place in a companion text by letting the device recognise a few seconds of the audiobook and searching the text for the words: when it listens, what it uses, what a result changes, the switch and permissions, the states the listener sees, and privacy.

## ADDED Requirements

### Requirement: Listening is on unless turned off
Settings SHALL have a switch "Find the place by listening". It SHALL be on unless the listener has turned it off, has answered Golpo's question with no, or the device cannot do it. A choice made before an update SHALL be kept, both ways; an installation that has stored none SHALL count as not asked. One plain sentence SHALL say what it does and that the audio stays on the device. Until the listener has answered Golpo's question or used the switch, nothing SHALL listen, and Settings SHALL say that Golpo will ask. While it is off, no recognition SHALL run, no permission SHALL be asked for and play and pause SHALL NOT move or mark the text. Switching off SHALL stop a running recognition; places already found SHALL stay.

#### Scenario: On after installation
- **WHEN** the listener opens Settings for the first time
- **THEN** "Find the place by listening" is on, the sentence beside it says what it does and that the audio stays on this device, and Settings says that Golpo asks before it listens

#### Scenario: An earlier choice is kept
- **GIVEN** an installation from before Golpo asked, where the switch is on
- **WHEN** Golpo reads the switch after the update
- **THEN** it is on, and a listener who never touched it counts as not asked

#### Scenario: Nothing runs while the switch is off
- **GIVEN** the switch is off and the Text tab is showing
- **WHEN** the listener pauses
- **THEN** no audio is read for recognition and nothing in the text has moved

#### Scenario: Switching off stops a recognition
- **GIVEN** a recognition is running
- **WHEN** the listener switches the feature off
- **THEN** the recognition is cancelled and no place is stored

#### Scenario: Restored backup asks again
- **GIVEN** a backup made while the switch was on
- **WHEN** it is restored on another device
- **THEN** the listener counts as not asked there

### Requirement: Golpo asks once before it listens
When the text of a book is first shown on a device that can listen to it, Golpo SHALL ask below the text, in one sentence that says what it does and that the audio stays on the device, with "Turn on" and "Not now". It SHALL ask also where the system asks for no permission. A permission of the system SHALL be requested only after a yes, on Android only after the explanation has been answered with yes too; missing language data SHALL be asked about in the same step. After a no to any of these, or to the system, the switch SHALL be off, one line SHALL say so, and Golpo SHALL NOT ask again by itself. After a no to the language data of a book in a further language, while the switch is on already, the no SHALL count for that language only: it SHALL be remembered beside the switch and kept out of backups, Golpo SHALL NOT ask for that language again by itself, the estimate SHALL serve there, and listening SHALL go on for the other languages. Turning the switch off and on in Settings SHALL forget these answers. After a yes to the language data the switch SHALL be on also when the data has not come yet. The question SHALL stay while the player is open. From the moment it is shown until a yes, the switch SHALL count as off, so that a question left without an answer does not come back.

#### Scenario: The text of a book is first shown
- **GIVEN** the listener was never asked, on a device that is ready to listen
- **WHEN** the text of a book is shown
- **THEN** Golpo asks in one sentence that says what it does and that the audio stays on this device, and nothing listens before the answer

#### Scenario: Yes to the question
- **GIVEN** Golpo's question is under the text
- **WHEN** the listener answers it with yes
- **THEN** the switch is on, the question is gone and the place is found, without a further question

#### Scenario: No to the question
- **GIVEN** Golpo's question is under the text
- **WHEN** the listener answers it with no
- **THEN** the switch is off, nobody was asked for a permission, and the question does not come back

#### Scenario: The question is left without an answer
- **GIVEN** Golpo's question is under the text
- **WHEN** the listener closes the player without an answer
- **THEN** the switch is off, nobody was asked for a permission, and the question does not come back

#### Scenario: Permission and language data in the same step
- **GIVEN** the listener was never asked, on an Android device without the permission and the language data
- **WHEN** the listener answers Golpo's question with yes
- **THEN** the explanation comes before Android's question, then the question about language data, and after a yes to each the switch is on

#### Scenario: The system's question is answered with no
- **GIVEN** Golpo's question is under the text, and the system will ask for a permission
- **WHEN** the listener says yes to Golpo and no to the system
- **THEN** the switch is off, the listener reads why, and the question does not come back

#### Scenario: Switched on before
- **GIVEN** the listener had turned the switch on before, and the permission is there
- **WHEN** the text of a book is shown
- **THEN** no question comes, and Golpo listens

### Requirement: When Golpo does not ask
Golpo SHALL NOT ask on a device, or for a text in a language, that cannot be listened to, or where the system has refused the permission before. It SHALL wait with its question while Cover shows, while the app is not in front, and while a dialog or a sheet lies over the text. A switch that is on SHALL NOT be asked about while the permission is there. When the permission is missing although the switch is on, as on a phone that was set up from another one, or after Android's "only this time", the question SHALL come once more, with the same rules.

#### Scenario: A device that cannot listen
- **GIVEN** the listener was never asked, on a device that cannot listen to this text
- **WHEN** the text of a book is shown
- **THEN** no question comes and nothing about listening is shown or said

#### Scenario: The question waits
- **GIVEN** the listener was never asked, on a device that is ready to listen
- **WHEN** the book is open with Cover showing, and then a dialog lies over the text
- **THEN** the question comes only when the text shows and the dialog is closed

#### Scenario: A switch that is on without a permission
- **GIVEN** the switch is on, and the system has no permission for Golpo
- **WHEN** the text of a book is shown
- **THEN** Golpo asks once, and the system is asked only after a yes

### Requirement: The switch says what the device can do
Before the switch goes on, the system SHALL check the device, its system version and the languages of the linked texts, or the app's language when no linked text names one; one ready language SHALL be enough. Where recognition is impossible or its permission refused, the switch SHALL stay off and SHALL say why and what helps. An unrecognised language SHALL NOT keep it off: a note SHALL say that it works for books in other languages. A condition lost later SHALL be shown in the same place.

#### Scenario: Ready at once
- **GIVEN** the device supports recognition in the text's language and the language data is there
- **WHEN** the listener turns the switch on
- **THEN** it is on, without a download question

#### Scenario: Device language without recognition
- **GIVEN** the device runs in a language it cannot recognise and a linked text is in a language that is ready
- **WHEN** the listener turns the switch on
- **THEN** it is on, without a download question

#### Scenario: Device cannot recognise speech by itself
- **GIVEN** the system offers no recognition on the device
- **WHEN** the listener looks at the switch
- **THEN** it cannot be turned on and the text says that this device or system version cannot do it

#### Scenario: Language is not supported
- **GIVEN** the text is in a language the device cannot recognise
- **WHEN** the listener opens the Text tab with the switch on
- **THEN** no recognition runs, and nothing about listening is shown or said

### Requirement: Permission and language data are asked for
A permission SHALL be asked for only after the listener has turned the switch on or said yes to Golpo's question in the Text tab, never at start-up. Language data SHALL be loaded only after the listener has agreed to a question that says that the device's system downloads it.

#### Scenario: Language data needs a download
- **GIVEN** the language is supported but its data is not on the device
- **WHEN** the listener turns the switch on
- **THEN** a question says that the system downloads the language data, and nothing is loaded before the listener agrees

#### Scenario: Download refused or failed
- **GIVEN** the question about language data is open
- **WHEN** the listener cancels, or the device is offline
- **THEN** the switch stays off and says that the language data is missing, with a way to try again

#### Scenario: Permission refused
- **GIVEN** the system asks for a permission
- **WHEN** the listener refuses it
- **THEN** the switch is off, says which permission is missing and offers the system settings

### Requirement: Android asks for the microphone after an explanation
Android 13 and later demand the microphone permission for speech recognition also when it hears a file. There the system SHALL ask for it only from the switch or after a yes to Golpo's question in the Text tab, and only after an explanation of Golpo that the listener has answered with yes; the text of the switch SHALL say that on some devices the microphone could open for up to 3 seconds and that Golpo records and stores nothing. No other part of the app SHALL ask for that permission. Before Android 13 there SHALL be no switch.

#### Scenario: Golpo explains before Android asks
- **GIVEN** an Android device that needs the microphone permission for its speech recognition
- **WHEN** the listener turns the switch on
- **THEN** Golpo explains why Android asks for the microphone, and Android's question comes only after a yes

#### Scenario: The explanation is answered with no
- **GIVEN** Golpo's explanation of the microphone question is open
- **WHEN** the listener answers the explanation with no
- **THEN** the switch is off without a message, and Android has asked nothing

### Requirement: The microphone stays closed on Android
On Android a recognition SHALL stop when the recogniser has not begun to read the book's audio within 3 seconds, and at once when a recording starts while it runs. One recognition in which nothing was read SHALL leave the switch on, and nothing SHALL be said. If nothing was read three times in a row, also with the app closed between, if words came although nothing was read, if the recording ended with the recogniser or if one started twice in a row, listening SHALL be switched off on this device for good, and the listener SHALL be told why. Only a recognition in which the audio was read SHALL end the count of three; one that was cancelled before SHALL change nothing. A single recording that goes on SHALL count as another app's and SHALL leave the switch on.

#### Scenario: The device does not keep to the book's audio
- **GIVEN** listening is on, on an Android device whose recogniser does not read the book's audio
- **WHEN** a recognition is stopped for it
- **THEN** the listener reads that listening was switched off on this device, and the switch cannot be turned on again

#### Scenario: The recogniser starts too slowly once
- **GIVEN** listening is on, on an Android device whose recogniser once does not begin to read in time
- **WHEN** a recognition is stopped for it
- **THEN** nothing is said, the switch stays on, and the next try works

#### Scenario: The recogniser does not start three times in a row
- **GIVEN** listening is on, on an Android device whose recogniser never begins to read
- **WHEN** three recognitions in a row are stopped for it
- **THEN** the listener reads that listening was switched off on this device, and the switch cannot be turned on again

#### Scenario: Another app begins to record
- **GIVEN** listening is on, on an Android device where another app begins to record
- **WHEN** a recognition is stopped for it
- **THEN** nothing is said, and the switch stays on

### Requirement: Only the book's own audio, only on the device
Recognition SHALL get audio only from the file of the audiobook that is loaded, and only the window before the current position, cut at the start of that file and of the chapter. It SHALL NOT use the microphone or the sound of other apps. It SHALL use only recognition that the system runs on the device and SHALL NOT fall back to a server. The window SHALL be deleted from memory after use and SHALL NOT be written to storage. The recognised words SHALL NOT be stored, logged, exported or shown.

#### Scenario: Window before the position
- **GIVEN** a book paused at 12:00 of a chapter
- **WHEN** Golpo listens
- **THEN** the audio given to the system is 11:45 to 12:00 of that book's file

#### Scenario: No recognition on the device means none
- **GIVEN** the system could recognise the language only through a server
- **WHEN** the listener pauses with the Text tab showing
- **THEN** nothing is recognised, and the last attempts say that the device cannot do it

#### Scenario: Works offline
- **GIVEN** the device is offline and the language data is installed
- **WHEN** the listener pauses with the Text tab showing
- **THEN** the place is found as when online

#### Scenario: Words are not kept
- **WHEN** a recognition ends, with or without a result
- **THEN** neither the audio window nor the recognised words are in the database, the logs, a backup or a file

#### Scenario: Audio is not on the device
- **GIVEN** the part of the book before the position is not downloaded or its file is missing
- **WHEN** Golpo would listen
- **THEN** no recognition starts, and the last attempts say that this part is not on the device

### Requirement: When Golpo listens
With the switch on and the Text tab showing, Golpo SHALL listen once when playback starts, once when it pauses, wherever that was pressed, and once when the Text tab is opened. Play and pause SHALL count when they have lasted one second. It SHALL never listen continuously, in the background or with the screen off, and never while the sleep timer fades or after the sleep timer paused the book, until the listener plays again. At most one recognition SHALL run at a time: one that is running SHALL go on when the listener plays or pauses, and no second one SHALL start beside it.

#### Scenario: Pause with the text showing
- **GIVEN** the switch is on and the Text tab is showing
- **WHEN** the listener pauses and stays paused for one second
- **THEN** one recognition runs for the current position

#### Scenario: Play with the text showing
- **GIVEN** the book is paused at a place that was not found, and the Text tab is showing
- **WHEN** the listener plays and it plays for one second
- **THEN** one recognition runs for the current position

#### Scenario: Pause under the cover
- **GIVEN** the switch is on and Cover is showing
- **WHEN** the listener pauses
- **THEN** no recognition runs

#### Scenario: Text tab is opened
- **GIVEN** the switch is on
- **WHEN** the listener changes from Cover to Text
- **THEN** one recognition runs for the current position and playback goes on as before

#### Scenario: Sleep timer
- **GIVEN** the sleep timer is fading the sound or has just paused the book
- **WHEN** the Text tab is showing
- **THEN** no recognition starts

#### Scenario: App leaves the foreground
- **GIVEN** a recognition is running
- **WHEN** the listener leaves the app or the screen goes off
- **THEN** the recognition is cancelled and nothing changes

#### Scenario: Seeking cancels
- **GIVEN** a recognition that a pause started
- **WHEN** the listener seeks or opens another book
- **THEN** the recognition is cancelled and nothing changes

#### Scenario: Playing on lets it go on
- **GIVEN** a recognition that a pause started
- **WHEN** the listener plays on before it has an answer
- **THEN** it goes on, no second one starts beside it, and the place is found

#### Scenario: Play and pause pressed quickly
- **GIVEN** the book plays and the Text tab is showing
- **WHEN** the listener presses pause and play several times within a second each
- **THEN** one recognition runs, after the last press

### Requirement: Listening costs little
Golpo SHALL skip a recognition when a correction point of either kind lies within 60 seconds of audio of the position, in low power mode, on a device that reports that it is hot, or in a chapter that has no estimate. A place with a correction point that near SHALL count as sure without a recognition, also in low power mode and on a hot device. A recognition that has not ended after 10 seconds, on Android after 25, SHALL be cancelled. Playback, scrolling and the controls SHALL NOT wait for a recognition.

#### Scenario: A point is already near
- **GIVEN** a place was found at 12:00 of the chapter
- **WHEN** the listener pauses at 12:40
- **THEN** no recognition runs and the place counts as sure

#### Scenario: Low power mode
- **GIVEN** the device is in low power mode
- **WHEN** the listener pauses with the Text tab showing
- **THEN** no recognition runs

#### Scenario: Hot device
- **GIVEN** the device reports that it is hot
- **WHEN** the listener pauses with the Text tab showing
- **THEN** no recognition runs

#### Scenario: Recognition takes too long
- **WHEN** a recognition has no result after 10 seconds
- **THEN** it is cancelled, nothing changes and the controls worked all the time

### Requirement: Listening does not repeat itself
Golpo SHALL NOT listen within 15 seconds of audio of a recognition that was cancelled or found nothing. One that a seek cancelled SHALL NOT count, because playing on after a longer pause goes back a few seconds. When the device says that it cannot tell where in a file the player is, Golpo SHALL NOT ask again for that file while the app runs; other files of the book SHALL NOT be affected.

#### Scenario: Paused again after a cancel
- **GIVEN** a recognition at 12:00 was cancelled because the listener left the app
- **WHEN** the listener pauses at 12:05
- **THEN** no recognition runs

#### Scenario: File with an uncertain clock
- **GIVEN** a book of several files, and the device cannot tell where in the first one the player is
- **WHEN** the listener pauses twice in the first file and once in the second
- **THEN** the device was asked once for the first file, and the place in the second is found

### Requirement: A sure result becomes an automatic correction point
A result SHALL count as sure only when enough of the recognised words agree with the text in order and no other place agrees nearly as well. A sure result inside the matched chapter SHALL be stored as an automatic correction point that ties the time of the last agreeing word to that word. At a chapter's last word the estimate SHALL then stay there. An unsure result SHALL change nothing. In a file where the player's time can be more than about 2 seconds off, nothing SHALL be recognised.

#### Scenario: Estimate is corrected on pause
- **GIVEN** the estimate is 40 paragraphs behind the narrator
- **WHEN** the listener pauses and the words are found once in the matched chapter
- **THEN** the estimated place moves to the paragraph being read and later positions follow from there

#### Scenario: Last words of a chapter
- **GIVEN** the narrator says the last words of a chapter 26 seconds before its audio ends, notes that are not read follow in the text, and a place was found 2 minutes earlier
- **WHEN** the listener pauses there
- **THEN** the estimate is at the last word that was said and stays there until the audio chapter ends

#### Scenario: Words that occur twice
- **GIVEN** the recognised words stand in two places of the text
- **WHEN** the search ends
- **THEN** the result is not sure and the estimate does not change

#### Scenario: Music, silence or an announcement
- **GIVEN** the window holds only music, silence or words that are not in the text
- **WHEN** the search ends
- **THEN** the estimate does not change

#### Scenario: Free reading is not disturbed
- **GIVEN** the listener has scrolled away and the text no longer follows
- **WHEN** a pause finds the place
- **THEN** the page does not move, and the text goes to the found place when the listener plays

### Requirement: The listener's own points win
Automatic points SHALL be stored apart from the listener's own correction points. An automatic point SHALL never change, move or delete one of the listener's own. Where the two contradict each other the listener's own SHALL be used and the automatic one SHALL be dropped, whichever came first.

#### Scenario: Own point stays
- **GIVEN** the listener marked 10:00 as paragraph 30
- **WHEN** listening at 12:00 finds paragraph 25
- **THEN** the listener's point is unchanged and the automatic one is not stored

#### Scenario: New own point beats an automatic one
- **GIVEN** an automatic point at 12:00 for paragraph 40
- **WHEN** the listener marks 11:00 as paragraph 50
- **THEN** the listener's point is stored and the automatic one is gone

### Requirement: Life of automatic points
Automatic points SHALL survive a restart. They SHALL NOT be in a backup. They SHALL be removed when the text is unlinked, with or without its file, when it is replaced or converted again, when the match of their chapter changes, and when the audiobook is deleted. "Clear corrections" SHALL remove both kinds, and its number SHALL count both.

#### Scenario: Automatic points survive a restart
- **GIVEN** a place was found by listening
- **WHEN** the app is closed and opened again
- **THEN** the estimate still uses it

#### Scenario: Not in a backup
- **WHEN** a backup is made and restored
- **THEN** the listener's own points are there and the automatic ones are not

#### Scenario: Match of the chapter changes
- **GIVEN** chapters 3 and 5 have automatic points
- **WHEN** the match of chapter 5 changes
- **THEN** the automatic points of chapter 5 are gone and those of chapter 3 stay

#### Scenario: Unlinking the text
- **WHEN** the text is unlinked and its file is kept
- **THEN** the automatic points are gone and the listener's own points are kept for a new link

#### Scenario: Clear both kinds
- **GIVEN** a chapter with one own and two automatic points
- **WHEN** the listener chooses to clear its corrections
- **THEN** the question names 3 corrections and all are removed after the yes

### Requirement: Another chapter is only suggested
When the words are found surely in another text chapter than the matched one, the system SHALL NOT change a match or store a point. It SHALL show one line that names the text chapter, with "Match this chapter" and "Not now". "Match this chapter" SHALL be an ordinary correction of that chapter with its Undo.

#### Scenario: Found in the next chapter
- **GIVEN** audio chapter 6 is matched to text chapter 6
- **WHEN** listening finds the words in text chapter 7
- **THEN** a line says that this sounds like chapter 7, and no match has changed

#### Scenario: Suggestion accepted
- **GIVEN** the line suggests text chapter 7 for audio chapter 6
- **WHEN** the listener chooses "Match this chapter"
- **THEN** audio chapter 6 is matched to text chapter 7 as a correction by the listener, with Undo

#### Scenario: Suggestion refused
- **WHEN** the listener chooses "Not now"
- **THEN** the line goes away and does not come back for this chapter while the player stays open

### Requirement: Another chapter needs clear evidence
Another chapter SHALL be suggested only when the words agree clearly, stand nowhere else in the whole text, and were not heard within 30 seconds of the ends of the audio chapter, where its mark may be off. Otherwise the result SHALL be not sure.

#### Scenario: Words that stand in a third chapter too
- **GIVEN** audio chapter 1 is matched to text chapter 1, and text chapters 2 and 3 tell the same
- **WHEN** listening hears words of both
- **THEN** no other chapter is suggested

### Requirement: What the Text tab shows
The Text tab SHALL have no button for listening and SHALL NOT show that Golpo listens. A place that was found SHALL move the estimate, and a text that follows the audio SHALL go there. It SHALL NOT offer Undo: the next play or pause or "I'm hearing this" corrects it. When no place was found, or listening could not run, nothing SHALL be shown or said, and the reason SHALL be in the last attempts in Settings.

#### Scenario: Found on pause
- **GIVEN** the text is following the audio
- **WHEN** a pause finds the place
- **THEN** the text goes to the place, and no button and no Undo is offered

#### Scenario: Quiet when nothing was found on pause
- **WHEN** a pause starts a recognition that finds nothing
- **THEN** no message is shown and nothing has moved

### Requirement: Play and pause show where the audio is
After each play and pause for which the place is sure, found just now or known by a correction point within 60 seconds, a text that follows the audio SHALL go to the place and then the sentence there SHALL be highlighted for 3 seconds: of a very long one the part around the word, and the paragraph when no sentence can be told. It SHALL be the sentence the audio has reached when the highlight appears. Without a sure place, in a text that was scrolled away, and after only opening the Text tab, nothing SHALL be highlighted. Scrolling by hand, a seek, another chapter and leaving the Text tab SHALL end it early.

#### Scenario: The sentence that was heard
- **GIVEN** the text is following the audio
- **WHEN** a pause finds the place
- **THEN** the sentence that was heard is highlighted, and 3 seconds later it is not

#### Scenario: The place is known already
- **GIVEN** a pause found the place a moment ago
- **WHEN** the listener plays on
- **THEN** the sentence that was heard is highlighted again, without a second recognition

#### Scenario: The answer comes while the book plays on
- **GIVEN** the text is following the audio
- **WHEN** the listener pauses, plays on, and the place is found 8 seconds later
- **THEN** the sentence the audio has reached by then is highlighted, not the one that was heard

#### Scenario: Nothing is highlighted in a text that was scrolled away
- **GIVEN** the listener has scrolled away and the text no longer follows
- **WHEN** a pause finds the place
- **THEN** nothing is highlighted

#### Scenario: Nothing is highlighted without a place
- **GIVEN** the text is following the audio
- **WHEN** the listener pauses and the result is not sure
- **THEN** nothing is highlighted

#### Scenario: Scrolling ends the highlight
- **GIVEN** the sentence that was heard is highlighted
- **WHEN** the listener scrolls the text
- **THEN** the highlight is gone

### Requirement: The highlight is quiet
The highlight SHALL be a background behind the words, SHALL leave every letter a contrast of at least 4.5 to 1 in every theme, and SHALL NOT move the text or draw in the margin. It SHALL fade in and out shortly, without the fade when motion is reduced. It SHALL NOT be announced and SHALL NOT move the focus.

#### Scenario: The text does not move
- **GIVEN** the text is following the audio
- **WHEN** the sentence that was heard is highlighted
- **THEN** every line stands where it stood, nothing is drawn beside the text and only the found place was announced

### Requirement: Play brings the text back
While listening works, the top row SHALL NOT show the position button of `chapter-matching`. Play SHALL turn following on and bring the text to the estimated place at once, before listening has an answer and wherever play was pressed: in Golpo, on a headset or in the system's controls. A place that is found SHALL then correct it. When nothing is found, or listening fails, is cancelled or is left out, the text SHALL stay at the estimated place and follow. A scroll by hand after play SHALL win over the result. Pause SHALL NOT move a text that was scrolled away.

#### Scenario: No position button while listening works
- **GIVEN** the switch is on and the Text tab is showing
- **WHEN** a pause finds the place
- **THEN** the position button was not shown at any time

#### Scenario: Back to the audio before the answer
- **GIVEN** the listener has scrolled away, the text no longer follows and the book is paused
- **WHEN** the listener plays and there is no answer yet
- **THEN** the text is at the estimated place and follows the audio

#### Scenario: Back to the audio without a place
- **GIVEN** the listener has scrolled away, the text no longer follows and the book is paused
- **WHEN** the listener plays and the result is not sure
- **THEN** the text is at the estimated place and follows the audio

#### Scenario: Play on a headset
- **GIVEN** the listener has scrolled away, the text no longer follows and the book is paused
- **WHEN** play is pressed on a headset
- **THEN** the text is at the estimated place and follows the audio

#### Scenario: Scrolling after play
- **GIVEN** the listener has pressed play and there is no answer yet
- **WHEN** the listener scrolls away and then the place is found
- **THEN** the text stays where the listener scrolled to

#### Scenario: Pause leaves a scrolled text alone
- **GIVEN** the listener has scrolled away and the text no longer follows
- **WHEN** the listener pauses
- **THEN** the text stays where the listener scrolled to

### Requirement: Opening the Text tab follows the audio
With the switch on, opening the Text tab SHALL show the estimated place and follow the audio, also when the listener had read elsewhere by hand before; only a scroll by hand, a chosen chapter or a link ends that.

#### Scenario: Opening the text follows the audio
- **GIVEN** the switch is on and the text was left at a place the listener had scrolled to
- **WHEN** the listener opens the Text tab again
- **THEN** the text is at the estimated place and follows the audio

### Requirement: The way back is announced
While listening works and no position button is there, the end of following by a scroll or a link SHALL be announced once and SHALL say that play brings the text back. The return by play SHALL be announced once.

#### Scenario: Screen reader without the position button
- **GIVEN** a screen reader is on
- **WHEN** the listener scrolls away while listening works
- **THEN** it is said once that the text no longer follows and that play brings it back, and play does

### Requirement: Where the position button stays
The position button SHALL be shown as `chapter-matching` describes it while the switch is off, where Golpo cannot listen to this text or on this device, and, as the notice of it, while the audio chapter has no matching text. It SHALL NOT appear for a moment while it is still being found out whether listening works, or while Golpo listens.

#### Scenario: Listening cannot work with this text
- **GIVEN** the text is in a language the device cannot recognise
- **WHEN** the listener opens the Text tab with the switch on
- **THEN** the position button is there and brings the text back after a scroll

#### Scenario: Audio chapter without a text while listening works
- **GIVEN** the switch is on and the Text tab is showing
- **WHEN** the audio enters a chapter without a matching text
- **THEN** the red position button is there, and goes in the next chapter with a text

### Requirement: Messages of the Text tab do not stay
Only what needs an answer SHALL stay in the Text tab until it is answered: Golpo's question with what follows from it, the language data of a text, and another chapter. The language data of a further language SHALL be asked about once when Golpo would listen and cannot; left without an answer, not again while the app runs. After "Not now" to Golpo's first question listening SHALL be off, and one line SHALL say that Settings can turn it on; after "Not now" to the data of a further language, while listening is on, one line SHALL say that Golpo does not listen to books in that language and still does for the others. Every other text SHALL go by itself after a few seconds.

#### Scenario: A question stays
- **WHEN** the language data for the text is missing
- **THEN** the question about it stays until the listener answers it

#### Scenario: A no to the data of a further language counts for that language only
- **GIVEN** listening is on and the language data of a book's language is missing
- **WHEN** the listener answers the question about the data with "Not now"
- **THEN** listening stays on for the other languages, the estimate serves for this one and the question does not come back, and one line says so

### Requirement: A failure of listening can be explained
The settings page SHALL show the last attempts with time, result and technical cause, and SHALL offer to copy them. Audio that cannot be read, a recognition that fails and a search that fails SHALL each have their own text there, and so SHALL whatever kept Golpo from recognising. A recognition that fails for a passing reason SHALL be tried once more. They SHALL NOT hold recognised words, titles, file names or paths, and SHALL stay on the device.

#### Scenario: Unreadable audio is named
- **WHEN** the audio of the place cannot be read
- **THEN** the last attempts say that this audio file cannot be read, not that something did not work

#### Scenario: The last attempts
- **GIVEN** a recognition failed with a technical cause
- **WHEN** the listener opens the last attempts in Settings
- **THEN** the attempt is listed with its time and cause, without any word that was heard and without the name of the book

### Requirement: Listening is accessible
The switch, the questions, the messages and the suggestion with its Undo SHALL be usable by screen reader and keyboard, SHALL have targets of at least 44 by 44 points on iPhone and 48 by 48 on Android, and SHALL fit a width of 320 points at 200 percent text size. A recognition SHALL NOT move the focus and SHALL be announced only when it changed the place, and then once. No state SHALL be shown by colour or movement alone.

#### Scenario: Screen reader hears the result
- **GIVEN** a screen reader is on
- **WHEN** a pause finds the place
- **THEN** the result is announced once and the focus stays where it was

#### Scenario: Large text on a small phone
- **GIVEN** a width of 320 points and 200 percent text size
- **WHEN** each state of the Text tab and the switch is shown
- **THEN** every word can be read and every action can be reached
