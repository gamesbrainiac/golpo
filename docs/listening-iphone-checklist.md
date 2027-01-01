# Finding the place by listening: iPhone checklist

For the owner, on the iPhone, with the TestFlight build. About 30 minutes, plus one evening for the battery. You need a downloaded or imported book with its text linked and a real narrator (the LibriVox "Beacon Second Reader" is fine). M4B is best. MP3 works too, but with a variable bit rate only up to 7 minutes for each file; a longer one is never listened to ("Last attempts" says why). Note each answer in the margin; the counts in step 3 matter most.

1. **Say yes to the question.** If the switch "Find the place by listening" in Settings, Finding your place, is on already from an earlier build and iOS still allows it, no question comes: go on with step 2. Otherwise open the text of a book: under the text Golpo asks once whether it may find your place, with "Turn on" and "Not now". Choose "Turn on". (After "Not now", or when you leave without an answer, it must not come back; the switch is then off, and you turn it on in Settings.)
   - iOS 26 or later: expect NO permission dialog of iOS, only Golpo's question. Golpo may then ask once whether iOS may download language data from Apple; choose "Download". It must not ask for the same language again and again.
   - If the switch goes on with "This device does not recognise English by itself; it works for books in other languages.", iOS has no usable speech model for English (a simulator does this). Steps 2 to 9 cannot work then: write it down, restart Golpo once, and tell us.
   - iOS 16.1 to 18: expect one dialog, "Golpo would like to access Speech Recognition".
   - Note your iPhone model and iOS version. If the switch refuses, copy its text.
2. **Open the Text tab** in the middle of a chapter. There is no button for listening, and Golpo shows nothing while it listens; the position button is gone while this works (it is there only with the switch off, where listening is impossible, and in red in a chapter without a text). Within a few seconds the text should be at the right place, while the audio plays on without a stutter.
3. **Ten pauses.** Pause at ten places, each more than a minute of audio from the others (several chapters, a quiet part, music, a long pause, a name or a number). After each, wait 5 seconds. Count: **found and right** (a sentence gets a quiet amber background for 3 seconds, and it is the one you just heard), **found and wrong**, **not sure** (nothing is highlighted). A highlight at a wrong place must never happen: tell us the chapter and time.
4. **Chapter start.** Pause just after the narrator announces a chapter. "Not sure" is fine; a wrong chapter is not. If a line suggests another chapter, try "Not now" once and "Match this chapter" once, then Undo.
5. **Own point wins.** Mark a paragraph with "I'm hearing this" and pause 20 seconds later. Your point must not move; the sentence there is highlighted at once, because the place is known.
6. **Play.** Scroll far away and pause: the text must stay where you are. Press play: it must come back at once and then highlight the sentence. Do the same with play on a headset. Scroll away right after play: the text must stay with you. Press play and pause quickly five times: one highlight, no stutter. There is no Undo: a wrong place is put right by the next pause or by "I'm hearing this".
7. **Flight mode.** On, repeat step 2 once. It should work the same.
8. **Low power mode.** On: a pause at a new place must highlight nothing and say nothing; play must still bring the text back.
9. **Sleep timer.** Let a 1 minute timer pause the book with the Text tab showing. Nothing should listen.
10. **Leaving.** Pause, wait a second, then lock the screen at once. Nothing changes.
11. **Off.** Turn the switch off: the position button is back, places found stay. Restart the app: the switch keeps its state.
12. **Battery.** Use the app for an evening with the switch on. Next day, Settings, Battery: note Golpo's share and your hours of listening.

**When something fails.** Nothing is highlighted, and nothing is said. Before you close Golpo or turn the switch off, open Settings, Finding your place, "Last attempts", choose "Copy" and send us the text. It has the time, the reason, the technical cause and the format of the audio, and no word, title or file name; so add which book it was, if you like, and your iPhone model. The list is empty again after a restart of the app.

Also tell us what felt slow or hot, or moved the text when you did not ask.
