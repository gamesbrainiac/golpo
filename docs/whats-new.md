# What's new in the test builds

For the lead: before a push to `main`, add a section at the top of the list below. GitHub puts it first in the description of the test
build on the [releases page](https://github.com/gamesbrainiac/golpo/releases), for the people who use the app.
`make whats-new-check` shows the text and finds mistakes. The rules are in [ci.md](ci.md#whats-new).

- The heading is the date: `## 2026-12-29`, and `## 2026-12-29 (2)` for a second section on the same day.
- Write what a person sees or can do now, in plain words. Leave out how it was built.
- When there is nothing to tell, the text is exactly: Nothing that you would notice in the app. Write it only when it
  is true. Without a new section the page says that no notes were written for the build.

## 2027-01-01 (2)

- Settings has a new look: a short list in place of one long page. Each section has its own icon and a line that says how it is set. Tap it for its page. On a tablet on its side, the list and the page stand next to each other.
- A book in the library that has a text shows a small open book on its cover.
- There is more room between the round "+" in the library and the books below it.
- AI summaries: when an answer of the AI breaks off in the middle, Golpo now notices after about 5 minutes at most, and no longer after up to 3 hours. You can then try again.
- AI summaries: the choice of AI companies is gone. You can now set up only an AI of your own, with an OpenAI-compatible address, such as Ollama or LM Studio on your computer. If you had set up a company, it stays in the list under its old name until you remove it. Golpo may ask you again before it sends text there, and it may no longer work.
- The question before text is sent now says the same for every address: who can read the text, and that it may cost money there.

## 2027-01-01

- New in the "Recap" tab: Golpo finds the people and places of your book by itself, so you no longer type their names. They are listed below the story so far, each with a short line. Tap one for a summary. "Someone missing?" is for a name the AI overlooked.
- If you already have summaries, "Find people and places" adds the list without writing the story again. To find the names, Golpo sends each chapter to your AI a second time. If you pay a company for its AI, a book costs more than before.
- New: "Read aloud" reads a summary to you with a voice of your device that works offline. The book pauses and goes on afterwards, if it was playing.
- New in Settings, "AI summaries": in place of a server of your own you can use OpenAI, Anthropic, Google Gemini or Groq with your own key. The company may charge you for it.
- You can save several AI sources and choose the one that all books use. Each keeps its own key, model and consent. Golpo never changes to another one by itself. The server you set up before is kept.
- New: "Prepare while charging". Golpo then writes the summaries of finished chapters while your device charges and is on Wi-Fi without a data limit. It is off at first, works only while the app is open or in the background, and a server of your own needs an https address for it.
- For models that read long texts at once, you can now choose up to 1,000,000 tokens.

## 2026-12-31 (2)

- Fixed for audiobooks that are one long file without chapters: with "Estimate position over the whole book" on, the position button above the text said "No matching text for this audio chapter" although the text followed. It now works as for other books.

## 2026-12-31

- New: summaries of what you have heard, written by an AI server of your own, such as Ollama or LM Studio on your computer. Set it up in Settings, "AI summaries". Until you do, nothing is sent and the player looks as before.
- The player then has a third tab, "Recap". It has the story so far, the chapters you have heard, and a field to ask about a person or a place. The book needs a companion text.
- A summary uses only the text up to where you have listened, so it does not give away what comes next. Golpo tells you what is sent, and asks before it sends text to your server for the first time.
- Each summary says which AI wrote it, how far it reaches, and that it can be wrong. You can leave the player while a long one is being written, and you can stop it.
- New in Golpo Open: the Audnexus plugin. It finds narrators, series, lengths, descriptions and covers for your audiobooks. You find it under Settings, Plugins, Add plugin; it is not installed by itself and needs no account. Its data is from Audible's catalogue, through the public Audnexus service, and covers load from an Amazon server. The store edition does not have it.
- If you installed Audnexus from a file before, it stays as it is, with its settings.

## 2026-12-30 (2)

- New on the page of each plugin: "Allow any website". Use it when a plugin cannot download because its files come from a site it did not name. It is off at first, and Golpo warns you before you turn it on: the plugin can then send what it knows to any website, including keys you entered. Turn it on only for a plugin you trust.
- When you remove a plugin, Golpo can now also remove the book details it added. It tells you how many books that would change. If you leave the switch off, the details stay. What you entered yourself always stays.

## 2026-12-30

- Golpo now finds your place in the text of a book by itself when you press play or pause. The ear button is gone. The sentence it finds is highlighted for 3 seconds.
- The first time you open the text of a book, Golpo explains this and asks once whether it may listen. It listens only to the sound of the book, on your device, and records nothing. You can turn it off in Settings. On a device that cannot do this, the estimated place stays as before.
- If you scroll away in the text, play brings you back to the narrator.
- The page of a book now shows its narrators, series, description, publisher, release date, language and ISBN, and says where they came from. You can change all of them with "Edit details".
- Golpo reads these details from your audio files when they are in there, also for books you added earlier.
- New: "Find missing details" for one book, for selected books or for the whole library. It asks the plugins you have turned on, and tells you first what is sent and to which plugins. What you entered yourself is never replaced.

## 2026-12-29

- The book you are listening to now stands first in the library, as a tile in amber. It replaces the separate card for going on with a book. Tap it to play on from where you stopped.
- The small player at the bottom is larger: a bigger cover, a bigger play button and larger text.
- The player controls now stand on clear glass, in the library and over the text of a book. What is behind them shines through while you scroll.
- You can group books and folders by dragging. Hold a book, drag it onto another one and let go: both are now in a new folder. Drag it onto a folder to add it there. Undo takes it back.
- "Move to" has a new first entry, "New folder". It does the same without dragging, also for several books at once.
- A folder now shows the covers of the first books in it.
