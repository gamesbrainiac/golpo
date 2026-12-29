# What's new in the test builds

For the lead: before a push to `main`, add a section at the top of the list below. GitHub puts it first in the description of the test
build on the [releases page](https://github.com/gamesbrainiac/golpo/releases), for the people who use the app.
`make whats-new-check` shows the text and finds mistakes. The rules are in [ci.md](ci.md#whats-new).

- The heading is the date: `## 2026-12-29`, and `## 2026-12-29 (2)` for a second section on the same day.
- Write what a person sees or can do now, in plain words. Leave out how it was built.
- When there is nothing to tell, the text is exactly: Nothing that you would notice in the app. Write it only when it
  is true. Without a new section the page says that no notes were written for the build.

## 2026-12-29

- The book you are listening to now stands first in the library, as a tile in amber. It replaces the separate card for going on with a book. Tap it to play on from where you stopped.
- The small player at the bottom is larger: a bigger cover, a bigger play button and larger text.
- The player controls now stand on clear glass, in the library and over the text of a book. What is behind them shines through while you scroll.
- You can group books and folders by dragging. Hold a book, drag it onto another one and let go: both are now in a new folder. Drag it onto a folder to add it there. Undo takes it back.
- "Move to" has a new first entry, "New folder". It does the same without dragging, also for several books at once.
- A folder now shows the covers of the first books in it.
