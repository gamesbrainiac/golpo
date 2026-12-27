# Finding the place by listening: iPhone checklist

For the owner, on the iPhone, with the TestFlight build. About 30 minutes, plus one evening for the battery. You need a downloaded or imported book with its text linked and a real narrator (the LibriVox "Beacon Second Reader" is fine). M4B is best. MP3 works too, but with a variable bit rate only up to 7 minutes for each file; for a longer one "Find my place" says "This does not work with this audio file." Note each answer in the margin; the counts in step 3 matter most.

1. **Turn it on.** Settings, "Find the place by listening" (starts off). Turn it on.
   - iOS 26 or later: expect NO permission dialog. Golpo may ask once whether iOS may download language data from Apple; choose "Download". It must not ask for the same language again and again.
   - If the switch goes on with "This device does not recognise English by itself; it works for books in other languages.", iOS has no usable speech model for English (a simulator does this). Steps 2 to 9 cannot work then: write it down, restart Golpo once, and tell us.
   - iOS 16.1 to 18: expect one dialog, "Golpo would like to access Speech Recognition".
   - Note your iPhone model and iOS version. If the switch refuses, copy its text.
2. **Open the Text tab** in the middle of a chapter. By itself Golpo shows nothing while it listens: within a few seconds "Place found" should appear and the text should be at the right place, while the audio plays on without a stutter. ("Listening..." appears only after "Find my place".)
3. **Ten pauses.** Pause at ten places, each more than a minute of audio from the others (several chapters, a quiet part, music, a long pause, a name or a number). After each, wait 5 seconds: the place may be found by itself. If it is not, choose "Find my place". Count: **found and right**, **found and wrong**, **not sure** ("The place was not found..."). When "Place found" shows, the marker must be in view beside the right paragraph. "Place found" at a wrong place must never happen: tell us the chapter and time.
4. **Chapter start.** Pause just after the narrator announces a chapter. "Not sure" is fine; a wrong chapter is not. If a line suggests another chapter, try "Not now" once and "Match this chapter" once, then Undo.
5. **Own point wins.** Mark a paragraph with "I'm hearing this", pause 20 seconds later elsewhere and choose "Find my place". Your point must not move; "You marked another place near here yourself, and that stays." is a good answer.
6. **Undo.** After "Place found", choose Undo, once at once and once after some seconds: the text goes back each time.
7. **Flight mode.** On, repeat step 2 once. It should work the same.
8. **Low power mode.** On: a pause must do nothing by itself and say nothing; "Find my place" must still work.
9. **Sleep timer.** Let a 1 minute timer pause the book with the Text tab showing. Nothing should listen.
10. **Leaving.** Choose "Find my place", then lock the screen at once. Nothing changes.
11. **Off.** Turn the switch off: "Find my place" goes, places found stay. Restart the app: the switch keeps its state.
12. **Battery.** Use the app for an evening with the switch on. Next day, Settings, Battery: note Golpo's share and your hours of listening.

**When something fails.** Golpo shows a short sentence, such as "That did not work. Nothing has changed.", and no technical cause; there is no place in the app to read it. Write down the sentence, the time, the chapter, the iPhone model and the iOS version. The cause (names and numbers, never a word of the book) goes to the iPhone's system log. With a Mac and a cable it should show there in the app Console: choose the iPhone, start, search for `companion texts`, then repeat the step. This has not been tried with a TestFlight build.

Also tell us what felt slow or hot, or moved the text when you did not ask.
