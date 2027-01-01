# Design

## What was tried and read (2026-12-29)

Four models summarised the first six chapters of "The Man Who Was Thursday" on a Mac: Gemma 4 E2B and E4B, Qwen 3.5 2B and 4B.

- Places were good, characters mostly right. Every model made clear mistakes about the plot, and the story so far inherits the mistakes of the chapter summaries. Gemma 4 E4B was the best of the four. Larger models were not tried: that is 1.1.
- No spoiler was seen when a model got only the text up to that point and was told to use nothing else.
- Asked about a place that the passages do not mention, both 2B models described another place. So Golpo itself checks that a name occurs before it asks (D6).

| Server | Finding |
| --- | --- |
| Ollama | OpenAI-compatible under `/v1`. Listens on `127.0.0.1:11434` until the user sets `OLLAMA_HOST`. The local server checks no token. Its context is 4,096 tokens unless `OLLAMA_CONTEXT_LENGTH` says otherwise ([FAQ](https://docs.ollama.com/faq), [authentication](https://docs.ollama.com/api/authentication)). |
| LM Studio | OpenAI-compatible under `/v1`, on the computer or the network. Tokens are optional from 0.4.0 and sent as `Authorization: Bearer` ([authentication](https://lmstudio.ai/docs/developer/core/authentication)). |

Android 17 asks for the permission `ACCESS_LOCAL_NETWORK` before an app that targets it may reach the home network ([Android](https://developer.android.com/privacy-and-security/local-network-permission)). iOS asks the user about the local network; Apple's pages could not be read by a tool, so 1.2 checks this on a device.

## Decisions

- **D1 One protocol first.** `GET {base}/models` and `POST {base}/chat/completions`, not streamed at first. The code asks an interface (`SummaryModel`: text in, text out, its context size), so that a company's own API or a model on the device can be added without touching the summaries.
- **D2 Plain HTTP only at home.** HTTPS is required, with one exception: an address that the user has typed and that is loopback, private (10/8, 172.16/12, 192.168/16, fc00::/7), link-local, or a name whose every resolved address is one of these. The check is made on the address that is really connected to, for every connection. Redirects are not followed. The screen says that text and token are readable for others on that network. This exception belongs to the AI client alone: plugins, downloads and updates keep their HTTPS-only rule, and a guard test holds that.
- **D3 The token** is kept in the secure storage of the device. It is never shown again, logged, put into a backup or an error message, and goes only to the address it was entered for. Changing the scheme, host or port removes it.
- **D4 What is sent**: the passages needed for the summary, the instruction, and the name of a person or place that the user asks about. Not the title, author, file names, the library or the position. Before the first request to an address the user sees this and agrees; a new address asks again. Book text, requests and answers are never logged.
- **D5 No spoilers.** The text ends at the paragraph the listener has reached, by the existing position map and at the cautious end of its estimate. The chapter that is playing is summarised only up to there. The furthest place heard counts, not the place after jumping back. Someone who only jumped ahead has not heard what lies between, so the furthest place comes from played audio.
- **D6 How a summary is made.** Chapter: its text; if that is longer than the context, in parts that are then joined. Story so far: from the stored chapter summaries. Character and place: Golpo searches the heard text for the name and sends the paragraphs, first and latest ones first when they do not all fit; if the name does not occur, it says so and asks nobody. The model is told to use only the passages.
- **D7 Context size.** A server that cuts a text off does so silently, and a summary of half a chapter looks right. Golpo assumes 4,096 tokens, counts cautiously, and lets the user raise it. When the server reports how many tokens it read, a number far below the expected one is an error with the advice to raise the server's context.
- **D8 Storage.** A summary is kept with the book: kind, name or chapter, the place it reaches, model, date and a fingerprint of the text. It is reused until the listener has gone on, the text or its matching has changed, or the user asks for a new one. Removing the book or its text removes them. They are not in backups, because they can be made again. The schema change comes after version 10 of `complete-book-details`.
- **D9 Honest labels.** Every summary says that an AI made it, that it can be wrong, which model it was and how far it reaches.
- **D10 Reading aloud** uses the voice of the system on Android and iOS through our own small platform code, without a new dependency. The book pauses and goes on afterwards only if it was playing.
- **D11 Ahead of time** is off by default. It works only while charging and on an unmetered network, one chapter at a time, only for chapters already finished, and only for books the user has started. iOS decides when it runs, so a recap may also have to be made when it is asked for.
- **D12 Model on the device** only after a trial on the owner's tablet and iPhone passes the bar set in 1.1, and then as an optional download.
- **D13 A Recap tab** beside Cover and Text (owner, 2026-12-29, idea B of the [mockups](https://claude.ai/artifact/N5TxyvSPJEQpQD5vvfwvL4)). From top to bottom: the story so far with its first lines, "Read aloud" and "Read all"; people and places with a field for a name and the names asked before; the chapters heard, the newest first. A summary opens inside the tab with a way back, and the player controls stay. The tab appears once a server is set up; for a book without a text it says that a text is needed. Before that, Settings is the only place that mentions summaries. The mockups also show the settings and the question before text is sent. Three tabs must fit a small phone with large text.
- **D14 Details the scenarios leave open** (lead, 2026-12-29). Consent is for an address and holds for every book; after a no, nothing is sent and the next request for a summary asks again. A server has cut the text off when it reports fewer than half of the tokens Golpo counted; a server that reports none is not judged. A name is matched as whole words, without regard to case or accents and with a possessive ending; other spellings and nicknames are not guessed. Turning "Prepare while charging" off stops the running work after the current request, and what is stored stays.
- **D15 What counts as heard** (SUM-301). The stored position and "finished" prove nothing, because a jump writes them too. SUM-302 therefore stores the stretches that were played (start and end in milliseconds of the book's time) behind `PlayedAudio`; a seek ends a stretch, and "Reset progress" clears them. A skip of up to 2 minutes counts as heard when more than that was played on both sides. The text ends 30 seconds, or a tenth of the audio since the last sure place, before the audio. Chapters with an uncertain match, a suspected shift, a text shared by chapters not all heard, or more text than the audio can have read give no text, and the reason is kept.
- **D16 Books begun before** (owner, 2026-12-29: "Ask once per book"). Where the library knows a position but no played audio up to it (a book from before this version, a restored backup), the Recap tab asks once: "Have you heard everything up to chapter 12?" A yes stores the audio before the position as heard; a no stores that the question was answered, and only what is played from then on counts. Nothing is counted without the answer, and the question does not come again for that book, unless "Reset progress" cleared what was heard. The answer is stored by SUM-302 and asked by SUM-305.

As built (SUM-302): the question also comes when a listener jumped more than two minutes ahead in a new book, since Golpo cannot know whether the part before was heard elsewhere. It is still asked once per book. After "Reset progress" stored summaries stay, so SUM-305 lists only those that are current.

- **D17 From the security review of the client** (2026-12-29, approved). The client itself asks for the consent of the address before it sends a text, so that no later screen can forget it. "Test connection" needs none: it sends the token to the address just typed and no book text. Address, token and consent are in no backup. **On a foreign network** a name such as `nas.local`, or the same private address, can lead to someone else's device, which would then get text and token over plain HTTP. The warning beside an `http` address says so and advises HTTPS or to use it only at home (SUM-202).

As built (SUM-202): the row in Settings is hidden behind `aiSummariesAvailable` until SUM-305 turns it on, because no screen may ask for a server while no summary can be made. The iOS text for the local network (`NSLocalNetworkUsageDescription`) ships from now on but is unused until then: nothing connects to an address in the home network, so iOS never shows it. iOS keeps keychain items when the app is deleted; what an earlier install left of the server is therefore deleted before anything is read or saved, when the library has no record of it. A withdrawal is recorded there too, so a consent that could not be deleted counts for nothing after a restart either.

As built (SUM-305): `aiSummariesAvailable` is on in every edition, and the row in Settings and the page behind it are there for everyone. The Recap tab needs an address and a model; without them the player is as before and does not look into the secure storage. The field for a name has two buttons, person or place, because the instructions differ (D6). Requests belong to the app and not to the tab: they go on when the player is closed, and stop when the book or its text is removed. The home network is asked for after the consent and before a request. A summary is shown as plain text.

*Earlier summaries.* Someone who listens while a summary is made has heard more than it covers by the time it is ready. So `recap()` also gives the stored summaries that lack only what was heard since: Golpo cuts today's heard text at the place a summary reaches, and its fingerprint must be the same. After "Reset progress", with another text or other matches, and while the question of D16 is open, there are none. The tab shows them with their label, which says that there is more since then; "Bring up to date" is the user's choice. They are for showing only and go into no new summary.

As built (SUM-203): Golpo explains the question of the system before it comes, and "Not now" saves and connects nothing. To know whether the explanation is needed, a name other than `.local` is looked up before the sheet is shown; when it is not found, iOS users see the explanation too, because a second lookup may succeed.

- **Android**: the app targets API 36 and must neither declare nor ask for `ACCESS_LOCAL_NETWORK`. A build that targets 37 or later declares it by itself, and on Android 17 the app then asks before "Test connection" and before a summary; Android then says whether it was refused.
- **iOS** has no way to ask or to look beforehand, so the explanation comes when the address is new. For a public address that belongs to a device in the same network iOS may ask without an explanation, and a refusal is then reported as a server that cannot be reached. A name that led elsewhere then and leads into the home network later is not explained again. After a failed connection Golpo opens one TCP connection with Apple's Network framework, sends no data on it, and learns from it whether iOS refused. Where the system does not say, or the app is in the background, the message names both reasons, an unreachable server and a refusal, and leads to the settings.
- **The rule of D2 is unchanged** for everything that carries data. The additional connection goes only to an IP address that is private, or to a `.local` name. The name is looked up anew for it, so the address can be another private one than the client tried. After "no server with this name" the client tried no address at all, and for a `.local` name iOS then makes the first connection; this one empty TCP connection is accepted. A direct connection is preferred, but with a proxy set for the Wi-Fi iOS may go through it when the direct one fails, and the proxy then learns host and port.
- **When the target becomes API 37**: a refusal also stops a server that has a public address besides the private one, or that is reached over a VPN. Every flavour then declares `ACCESS_LOCAL_NETWORK`, which the store page shows. Cast needs the permission too and does not ask for it yet.

SUM-306 checks on a device: on an iPhone (the simulator has no local network privacy) the first connection with "Allow" and with "Don't Allow", with an address and with a `.local` name, leaving the app while the question is open, a refusal taken back in the settings, a server that is switched off, and the same with a proxy set for the Wi-Fi; on Android 17 that the server is reached with today's target, also after "Nearby devices" was refused under "Play on".

- **D18 No "Sign in with ChatGPT"** (owner, 2026-12-30). OpenAI describes the use of a person's own ChatGPT plan for "open-source and locally hosted apps", with a callback on `127.0.0.1` only, for Plus and Pro, as a preview ([overview](https://developers.openai.com/siwc/token-sharing-open-source), [sign-in](https://developers.openai.com/siwc/token-sharing-open-source/sign-in)). Its page for [phone apps](https://developers.openai.com/siwc/native-mobile) covers signing in and says nothing about using the plan. An own API key (5.1) is the way to use OpenAI.

- **D19 Models, bar and instructions** (SUM-101, 2026-12-30). Tried on a Mac with an M1 Max and 32 GB, through Ollama and the same request Golpo sends: 8 chapters of "The Man Who Was Thursday" and 10 of "The Beetle", 26 summaries for each model, read against the books by the lead.

  | Model (download) | 26 summaries, without thinking | Finding |
  | --- | --- | --- |
  | Gemma 4 26B (16 GB) | 4 min | **Recommended.** The plot is right, a wrong detail now and then. A chapter takes about 10 seconds. |
  | Gemma 4 12B (7.7 GB) | 8 min | Below the bar. With the final instructions its story so far said that Gregory, not Syme, is the detective, and it took two narrators for one person. Name it only as a fallback for computers with less memory, with that warning. |
  | Qwen 3.5 27B (19 GB) | 19 min | The most detail, but swaps people now and then ("Sunday commands Syme to reveal himself"). |
  | gpt-oss 20B (13 GB) | 4 min | Not recommended: invents events (a shot is fired, Sunday "has recently died"). |

  *The bar.* No event after the place reached. No main event invented or given to the wrong person. A disguise or a lie is told as one. Earlier events told late are marked as earlier. At most one wrong detail in a chapter summary. A model that misses this in more than one of ten summaries is not recommended.

  *Thinking off.* These models think before they answer unless told otherwise: Gemma 4 12B then took 2 to 5 minutes for a chapter and was not clearly better, Gemma 4 26B took 105 seconds for a chapter instead of about 20 with its loading (one chapter tried). Golpo sends `reasoning_effort: "none"`. A server that refuses the field with a 400 is asked once more without it, at the same address and under the same consent, and Golpo remembers that for the address.

  *Instructions.* Use only the text, not what the model knows of the book; do not guess what comes next; keep apart what happens, what someone says or believes, and what is a disguise; say "someone" rather than guess a name; an "I" is told in the third person, by name when the text gives it; the language of the text; plain sentences in the present tense, no headings, lists or opinions. Chapter: 100 to 150 words, ends with the situation at the end. Story so far: 150 to 250 words in the order in which things happened, not the order of telling. Person or place: at most 80 words, and it says so when the text does not tell.

  *People need more than passages.* In a story told by an "I" the name hardly occurs: "Holt" was in one paragraph of nine chapters he tells. For a person or place Golpo therefore sends the stored chapter summaries that contain the name as well as the passages, both only up to the place reached. This adds to D6. If the name occurs in neither, nobody is asked.

  *Long chapters* cut into three parts and joined lost some detail and gained no errors, so a context of 4,096 tokens works.

  *As built (SUM-303).* `SummaryService` makes all four and stores them. Golpo counts tokens twice, by weights for each script: once to decide what fits, once to judge what the server read (D14). The weights come from measurements with Gemma 4 26B and English novels with three models; they are in `token_estimate.dart`. Gemma 4 26B needs for each character: Tamil 0.21, Burmese 0.35, Thai 0.37, Georgian 0.43, Khmer 0.46, Hebrew 0.47, Korean 0.53, Amharic 0.56. Golpo allows 1.2 for Thai, Burmese, Georgian, Khmer and Ethiopic, and 2.5 for a script nobody measured. A server that reports no token count, or zero, is not judged at all (D14), so there a cut always goes unnoticed. With any other server it can go unnoticed only where the context set in Golpo is larger than the server's own, or where a model needs more tokens than Golpo allows for. Of an English text a loss of up to about 30 percent can then go unnoticed, of a Russian, Chinese or Japanese one up to about 45 percent, of a Greek, Arabic, Hebrew, Hindi or Bengali one up to about 70 percent, of a Thai, Burmese, Georgian, Khmer or Amharic one up to about 80 percent. An older model that needs one token or more for each letter of an Indian script can lose even more without being noticed, because Golpo expects only a fifth of a token there. A model that refused the field at an address is remembered until the app ends. Chapter summaries that do not fit together are first shortened to 80 words for each group; one that fills half of the room or more is shortened by itself. When that does not help, the user is told to raise the context. No script is known to need more than 4,096 tokens for the story so far; one that nobody measured costs one more request for each chapter. With fewer than 250 words heard there is no story so far. The words of the instructions are part of the fingerprint. A chapter with fewer than 100 words heard goes into the story as it is, and a preface or a licence that was read out stays out of it. For a person only the chapter summaries already stored are used; none is made for the question.

As built (SUM-502): Anthropic is a company like the others (address, key, consent and screen are the same) and has a protocol of its own, which `AiServerClient` picks by the address; the format is in `anthropic_messages.dart`, with links to the documentation read on 2026-12-31.

- **The key** goes into `Authorization: Bearer`. Anthropic calls `x-api-key` the older way and takes only one of the two. A key for a whole organization needs a workspace id as well, which Golpo does not ask for; a key of one workspace works.
- **Thinking off** has another value for some Claude models, and some always think. Golpo therefore looks the model up before the first question, without book text, and sends what the model takes, or a low effort when it always thinks. The answer may have 16,000 tokens, thinking included.
- **After a 400** nothing is sent again, unlike D19: with Anthropic it can also mean a spending limit.
- **No model is preset.** The list comes from the company, newest first.

As built (SUM-401): "Read aloud" stands beside "Read all" and on every open summary; while it reads it is "Stop reading". The rules are in `ReadAloud` (golpo_core), the voice is `TextToSpeech` on Android and `AVSpeechSynthesizer` on iOS.

- **The book** goes on when the reading ends, is stopped or fails. After a call it goes on when the call is over, as it would without a reading. A second reading during the call changes nothing about that. It stays paused after lost headphones or when another app takes the sound. **A pause means silence** (lead, 2026-12-31): a pause from a headset, a car or the lock screen ends the reading, and the book stays paused. Android delivers the pause key and the play key of a headset as the same press, so any single press of it during a reading is taken as a pause; the next one plays the book. Playing the book, on the screen, in the notification or on the lock screen, ends the reading. So do another book, closing the player, and leaving the page of a summary other than the story so far.
- **Offline.** Some Android voices send the text to a server. Golpo takes only a voice that Android reports as installed and as needing no network, and otherwise says that the device has none for the language. It cannot check what the speech service of another maker does with a text beyond that report, nor what a voice from another app does on iOS.
- **"Make it again"** (lead, 2026-12-31) ends the reading of the old summary when the new one is asked for, like a stop by the user. The reading also ends when the summary is no longer shown, for example because the text was removed.
- **The language** is that of the text, or of the app when the text gives none, "und" or something that is no language tag.
- **Android in the background.** While a summary is read the book is paused and Golpo has no foreground service, and Android refuses to start one from the background. The screen therefore stays on during the reading, and leaving the app or locking the screen ends it; the book then goes on. On iOS the reading goes on with the screen locked.

- **D20 People and places are found by Golpo** (owner, 2027-01-01: "The user should not have to type in the names"). The Recap tab lists the people and places of what was heard, each with a line that says who or what it is; a tap makes the summary of D6. Nobody has to type a name; a small "Someone missing?" keeps the field for a name the model overlooked.
  - *Where they come from.* When Golpo summarises a chapter it also asks for its people and places. 7.1 decides by a trial whether that is part of the same request or a second one, and settles the words. A chapter summarised before this version gets its names with the next update of the story so far, without a new summary.
  - *One person, one entry.* "Jonathan", "Mr. Harker" and "Harker" are joined by a last request over the names and lines of the chapters heard. Two entries are better than a wrong join, and a disguise that the text heard has not lifted stays two.
  - *Checked by Golpo.* A name that does not occur in the heard text as whole words is dropped, so an invented one or one the model knows from elsewhere is never shown. An answer that cannot be read costs the names of that chapter and not its summary.
  - *No spoilers.* Names follow the rules of a summary: only text that was heard, reused until the text, its matching or the instructions change, hidden after "Reset progress", removed with the book or its text, in no backup.

  *As tried (SUM-701, 2027-01-01).* On the owner's Mac (M1 Max, 32 GB) through Ollama with the request Golpo sends: 24 chapters ("The Man Who Was Thursday" 1 to 8, "The Beetle" 1 to 10, "Dracula" 1 to 6), Gemma 4 26B and 12B, read against the books. Other agents ran tests on the Mac, so the times are upper limits.

  **Decision: a second request over the text of the chapter, and one over the list of names.** The instructions of the summaries stay as they are, so no stored summary is made again, and a chapter summarised before gets its names the same way.

  | Gemma 4 26B, average for a chapter | Seconds | Tokens read | Tokens written | Main people found |
  | --- | --- | --- | --- | --- |
  | Summary as today | 12 | 4,617 | 176 | |
  | (a) Names in the same request, first and last wording | 15 to 16 | 4,800 to 4,939 | 280 to 293 | 72 and 74 of 75 |
  | **(b) Second request over the text, final wording, two runs** | **11 more** | **4,857 more** | **130 more** | **75 and 75 of 75** |
  | (c) Second request over the summary | 2 to 3 more | 478 to 610 more | 77 to 87 more | 62 and 64 of 75 |

  The 75 are a list made by hand of the people who matter in each chapter. Gemma 4 12B with (b) found 74, in 20 seconds for a chapter.

  - *(a) is cheapest but was not chosen.* Two of 24 answers of the first wording left out the third part of the lines. Its summaries read much like today's, with a few more wrong details (Gregory disguised as "an aimless poet" instead of an anarchist, the Hotel Royale moved to Bistritz), too few to prove a loss and enough not to risk one. It would also make every stored summary again.
  - *(c) misses whom the summary leaves out* (four of the seven at the table in chapter 6 of "Thursday"), answered a summary without names with a question for the text, and joined Gregory with "Thursday".
  - *The price of (b)*: a chapter is read twice, so input tokens double and a chapter takes about twice as long. The story so far must not wait for names.

  **1. Names of a chapter.** The user message is the heard text of the chapter, cut into the same parts as for the summary when it is too long; each part is asked by itself. Instruction:

  ```text
  You help a listener of an audiobook to remember who is who. Use only the text you are given. Do not use anything you know about the book, its author or its ending. Keep apart what is so, what a character only says or believes, and what is a disguise or a lie. Write one line for each person and each place, always with three parts, like this, and nothing else:
  PERSON | Anna Vale; Miss Vale | a nurse who looks for her brother
  PLACE | Port Ellis | the harbour town where Anna Vale works
  These two lines only show the form: PERSON or PLACE, then the name, then in at most 12 words who or what it is in this chapter.
  List the people who have a part in this chapter or matter to someone in it, and the places where something happens or where someone goes or lives: at most 12 people and 6 places, the most important first. Leave out peoples, gods, authors, historical figures, and everyone and everything that is only mentioned in passing.
  A person is listed only under a proper name, or under a title with a capital letter by which the text calls that person, such as "the Colonel". A place is listed only under a proper name. Who or what has no such name gets no line: never write a description in place of a name, nor a word like "I" or "the narrator". Write a name exactly as it stands in the text, and only names that stand in the text. When the text calls one person by several names, write them in one line with a semicolon between them, the fullest first; when you are not sure that it is one person, write two lines. Someone in disguise gets one line for each name until the text says who it is. When the story is told by an "I" whose name the text gives, that person belongs in the list too. Keep the words PERSON and PLACE as they are, and write the rest in the language of the text. If the text has no such name at all, write only a hyphen. Never leave out the third part: every line ends with who or what it is.
  ```

  *Reading the answer.* Plain lines, no JSON. A line counts when it starts with PERSON or PLACE, whatever stands before it that is no letter and in any case, and a `|` or `:`. Then split at `|`, the names at `;`. Trim quotation marks, asterisks and spaces. A missing third part is no error: the entry has no line. Every other line is skipped. A hyphen is an empty list, and so is an answer whose entries all fail the check. An answer with no such line and no hyphen cannot be read.

  *The check, for each name against the text that was sent* (the chapter or its part, which is stricter than all the heard text: in chapter 4 of "Dracula" two wordings of the instruction gave "Mina Harker", long before the book marries her, and only this check removed it). A name stays when
  - it occurs as whole words by the rules of `NameQuery`; this needs the places found, not only yes or no;
  - it has two letters or more, except in a script without spaces, and is not "NONE";
  - the text writes it as a name: somewhere with a capital letter that the start of a sentence does not explain. A single word that occurs only at sentence starts stays too, unless it also occurs in small letters. Scripts without capitals skip this rule.

  An entry without a name left is dropped. This removed about a quarter of the entries ("the driver", "the room", "I"), because both models list people without a name although they are told not to. After it nobody was left who is not in the text.

  **2. Joining by Golpo, without a model**, chapter by chapter and only within PERSON or within PLACE. Names are compared folded, as by `NameQuery.key`. A new entry goes into an older one without a line from the same chapter when both have the same first name in the list, two names in common, or one in common that has two words with a capital. Afterwards an entry whose first name stands among the names of exactly one other goes into that one, if they share no chapter and no third entry has a name with the same last word: "Gregory" goes to "Lucian Gregory; Gregory", but not when "Rosamond Gregory" is listed too.

  **3. The last request** joins the rest and writes the lines. The user message has one line for each entry, with the first and the two latest lines of its chapters:

  ```text
  1 | PERSON | Lucian Gregory; Gregory | Chapter 1: an anarchic red-haired poet. Chapter 7: a person Syme might keep faith with.
  ```

  Instruction:

  ```text
  You help a listener of an audiobook to remember who is who. Use only the text you are given. Do not use anything you know about the book, its author or its ending. Keep apart what is so, what a character only says or believes, and what is a disguise or a lie. The text is a numbered list of people and places from the chapters heard so far, in the order of the book. Each line has a number, PERSON or PLACE, the names, and what single chapters say. The same person or place can stand in several lines under other names. Write one line for each person and each place, like this, and nothing else:
  3 | a nurse who looks for her brother in Port Ellis
  1, 7 | the captain of the ferry, who hides a letter
  First the number, or all the numbers that are the same person or place, then in at most 15 words who or what it is. Say what helps most to remember them, not every detail. Write no name in front of the line, only the numbers, and leave out no number that belongs to it.
  Put numbers together only in these cases: the very same name stands in both lines, as "Vale" in "Anna Vale; Vale" and in "Vale", and nothing in the descriptions speaks against it; one name is a shorter or longer form of the other, such as "Vale" and "Anna Vale", the descriptions fit together and nobody else in the list could be meant; or a description says that they are the same. Otherwise write separate lines. Two people of one family are two lines. That two descriptions are alike, or that you think you know the book, is no reason to put numbers together; two descriptions that have nothing to do with each other speak against it. A disguise and the person behind it stay two lines unless the list says who is behind it. When you are not sure, write separate lines. Never put a PERSON and a PLACE together. Use every number exactly once. Write in the language of the list, and use only what the list says.
  ```

  *Reading the answer.* Numbers, a `|`, the line. The model answers with numbers, so it cannot bring in a name. A name of the entry repeated in front of the line is cut off. A line is refused when a number is unknown or was used before, when it puts a PERSON and a PLACE together, or when
  - two of its entries have lines from the same chapter and no name in common: who read the chapter saw two people; or
  - one of its entries has nothing to do with any of the others: no last word of a name of one occurs in the names or lines of the other.

  An entry without an accepted line keeps its own, with the line of its latest chapter. So a failed answer costs joins and never an entry. These refusals are needed: the 12B model wrote "2, 8" and would have made Syme and Gregory one, and the 26B model once put Harker and Dracula together. The rule about the same chapter refused both. The rule about having nothing to do with each other was added afterwards and run over 32 stored answers: it loses none of their 111 joins.

  Joins that were accepted are kept and the next chapter starts from them, so the list does not change back and forth; this was tried chapter by chapter for the three books. It starts anew when the text, its matching or an instruction changes. 36 entries took 7 to 11 seconds, about 1,500 tokens read and 500 written. Allow 20 tokens for each entry in the answer, which is more than the 1,024 of a summary from about 50 entries on. When the list does not fit, leave out places first, then people with one chapter, the oldest first; they keep their own lines.

  *Result.* After the refusals no wrong join in any of the runs with the final wording (26B: 20 over the lists of the books, and the runs chapter by chapter; 12B: 4). Cut off before chapter 8 of "Thursday" the Professor and "Mr. Wilks" stay apart. After it the Professor and the actor Wilks are one, as the chapter says, and the "Mr. Wilks" of chapter 4 stays alone, because the text does not say that he is the actor. Lists made by hand in which someone who knows the book would join too early also stayed apart: Jekyll and Hyde; Dantès, Busoni, Wilmore, Sinbad and the Count of Monte Cristo; Marjorie Lindon and her father.

  **What stays weak.**
  - Joins are missed, differently from run to run: "Marquis" beside "Marquis de St. Eustache", "Jonathan" beside "Jonathan Harker". That is the safe side.
  - A line is sometimes wrong: Gogol stays "an anarchist" in the chapter that reveals him as a policeman, and Witherspoon "opposes" the Gregory he seconded. The 12B model made Lucy Jonathan's fiancée. The label of D9 belongs on the list too.
  - Minor people and places come along (names on tombstones, streets passed, a password that is a name). Show people before places and those with the most chapters first.
  - Someone who has no name is not listed, such as the man in the bed in "The Beetle". "Someone missing?" does not help there either.
  - With parts of 1,500 words, as for 4,096 tokens, the main people were found, but there were more minor ones and worse lines ("Arthur, the fiancé of Mina").
  - Languages: one short passage each in German and Japanese, written for this. The form held. Where names are inflected a base form can be dropped ("Schwarzer See" for "zum Schwarzen See"), and in German the rule about capitals lets nouns such as "der Förster" through.
  - One request to the 12B model had not ended after 15 minutes and was stopped; the cause was not found, and five repeats took under 10 seconds each. The time limit of a request must cost the names of that chapter only.
  - Not tried: models other than these two, and a whole novel.

  *As built (SUM-702).* `SummaryService.findNames` is a job of its own that the Recap tab starts after a story so far; it makes what is missing and ends at once when nothing is. The list is part of `recap` (`BookNames`). Where the text above was silent:
  - *Turns.* A names job begins no chapter while a summary is asked for. Names are made for the chapters that the story has a summary of: no preface, none with fewer than 100 words.
  - *Lost chapters.* A timeout, a refusal, a cut-off or an unreadable answer costs one chapter; two in a row, or any other failure, end the job. The next job tries the chapters that failed least first.
  - *Parts.* The instruction for names is longer than that of a summary, so with a small context its parts are smaller. A part counts as a chapter for the rules of joining, because who read one part did not see the others. A model that lists one name twice in an answer gives one entry.
  - *Lines.* The line of the last request is shown until a later chapter says something about the entry. An entry joined by the model is shown under its fullest name.
  - *Spoilers.* A joined list is used only when every chapter it is from still counts as heard; otherwise the names of the single chapters are shown until it is made again.
  - *A person's summary* looks for all names of the entry. The instruction keeps its words; in the place of the name stands "Mr. Harker, also called Jonathan", which was not tried with a model. The names are not part of the fingerprint, so a stored summary stays valid until the listener goes on.

- **D21 Context up to 1,000,000 tokens** (owner, 2027-01-01). The choices go on after 131,072 with 262,144, 524,288 and 1,000,000, a little under what "1M" models take. The default stays at 4,096, because a server that cuts off does so silently (D7). The time limit of one request and the sizes Golpo allows for a request and an answer must fit the largest choice; the cut-off check of D14 stays. Passages for a name are limited to what helps the answer, not to what fits: with a company every token costs the user money. The story so far is still made from the chapter summaries.
- **D22 Several AI sources, one in use** (owner, 2027-01-01). The user can save several sources, own servers and companies, two of the same company too, and picks the one that all books use. Each has its own name, address, key, model, context size, consent and "Prepare while charging". A key, a consent and a withdrawal belong to one source and are never used for another; two sources at the same address share nothing. This replaces the rule of 5.1 that switching removes the key and the consent: the key stays with its source, and the source switched to gets none of it.
  - *Changing the one in use* ends running requests and drops the model that was handed out, as a change of the server does today. The next request uses the new source, and asks for its consent if that is missing. Nothing falls back to another source by itself: text goes only where the user chose.
  - *Stored summaries stay*, with the model on their label; "Make it again" uses the source in use.
  - *Removing a source* deletes its key first. When it was the one in use, none is, until the user picks one.
  - *The server set up before* becomes the first source with everything it has, and nobody is asked again. An interrupted move loses nothing and can run again.

- **D23 The story so far from the whole text** (owner, 2027-01-01: "add it as an option that's off by default"). Made from chapter summaries, the story so far inherits their mistakes. With the option on, its last request reads the text heard instead, in one piece, after D5.
  - The option belongs to an AI source (D22), because its price does: the screen says that each update then sends everything heard so far, takes longer, and costs more with a company.
  - It is used only when the whole text fits the context chosen. Otherwise the story is made from the chapter summaries as before, and the tab says why.
  - Chapter summaries and names are made as before: the chapters and D20 need them. Work ahead of time never sends the whole text.
  - Turning it on or off makes no stored summary outdated; it counts from the next update or "Make it again". The label says which way a story was made.
  - The instruction for it gets its own trial against the bar of D19, and the time limit of a request allows for a slow home server (D21).

## Risks

- A summary that is wrong and sounds sure. D9 helps; the bar of 1.1 decides which models we recommend.
- A slow home server: a chapter can take minutes. Every request can be stopped, and leaving the screen does not lose a finished one.
- Reviewers of the stores ask for clear consent before text goes to an AI company. D4 is that consent.
- Book text belongs to its publisher. It goes only where the user sends it, and nowhere by default.
