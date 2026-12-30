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
- **D4 What is sent**: the passages needed for the summary and the instruction. Not the title, author, file names, the library or the position. Before the first request to an address the user sees this and agrees; a new address asks again. Book text, requests and answers are never logged.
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

As built (SUM-203): Golpo explains the question of the system before it comes, and "Not now" saves and connects nothing. To know whether the explanation is needed, a name other than `.local` is looked up before the sheet is shown; when it is not found, iOS users see the explanation too, because a second lookup may succeed.

- **Android**: the app targets API 36 and must neither declare nor ask for `ACCESS_LOCAL_NETWORK`. A build that targets 37 or later declares it by itself, and on Android 17 the app then asks before "Test connection" and before a summary; Android then says whether it was refused.
- **iOS** has no way to ask or to look beforehand, so the explanation comes when the address is new. A name that led elsewhere then and leads into the home network later is not explained again. After a failed connection Golpo opens one TCP connection with Apple's Network framework, sends no data on it, and learns from it whether iOS refused. Where the system does not say, or the app is in the background, the message names both reasons, an unreachable server and a refusal, and leads to the settings.
- **The rule of D2 is unchanged** for everything that carries data. The additional connection goes only to an IP address that is private, or to a `.local` name. The name is looked up anew for it, so the address can be another private one than the client tried. After "no server with this name" the client tried no address at all, and for a `.local` name iOS then makes the first connection; this one empty TCP connection is accepted. A direct connection is preferred, but with a proxy set for the Wi-Fi iOS may go through it when the direct one fails, and the proxy then learns host and port.
- **When the target becomes API 37**: a refusal also stops a server that has a public address besides the private one, or that is reached over a VPN. Every flavour then declares `ACCESS_LOCAL_NETWORK`, which the store page shows. Cast needs the permission too and does not ask for it yet.

SUM-306 checks on a device: on an iPhone (the simulator has no local network privacy) the first connection with "Allow" and with "Don't Allow", with an address and with a `.local` name, leaving the app while the question is open, a refusal taken back in the settings, a server that is switched off, and the same with a proxy set for the Wi-Fi; on Android 17 that the server is reached with today's target, also after "Nearby devices" was refused under "Play on".

- **D18 No "Sign in with ChatGPT"** (owner, 2026-12-30). OpenAI describes the use of a person's own ChatGPT plan for "open-source and locally hosted apps", with a callback on `127.0.0.1` only, for Plus and Pro, as a preview ([overview](https://developers.openai.com/siwc/token-sharing-open-source), [sign-in](https://developers.openai.com/siwc/token-sharing-open-source/sign-in)). Its page for [phone apps](https://developers.openai.com/siwc/native-mobile) covers signing in and says nothing about using the plan. An own API key (5.1) is the way to use OpenAI.

- **D19 Models, bar and instructions** (SUM-101, 2026-12-30). Tried on a Mac with an M1 Max and 32 GB, through Ollama and the same request Golpo sends: 8 chapters of "The Man Who Was Thursday" and 10 of "The Beetle", 26 summaries for each model, read against the books by the lead.

  | Model (download) | 26 summaries, without thinking | Finding |
  | --- | --- | --- |
  | Gemma 4 26B (16 GB) | 4 min | **Recommended.** The plot is right, a wrong detail now and then. A chapter takes about 10 seconds. |
  | Gemma 4 12B (7.7 GB) | 8 min | Usable when there is less memory. More odd sentences. |
  | Qwen 3.5 27B (19 GB) | 19 min | The most detail, but swaps people now and then ("Sunday commands Syme to reveal himself"). |
  | gpt-oss 20B (13 GB) | 4 min | Not recommended: invents events (a shot is fired, Sunday "has recently died"). |

  *The bar.* No event after the place reached. No main event invented or given to the wrong person. A disguise or a lie is told as one. Earlier events told late are marked as earlier. At most one wrong detail in a chapter summary. A model that misses this in more than one of ten summaries is not recommended.

  *Thinking off.* These models think before they answer unless told otherwise: Gemma 4 12B then took 2 to 5 minutes for a chapter and was not clearly better. Golpo sends `reasoning_effort: "none"`. A server that refuses the field with a 400 is asked once more without it, at the same address and under the same consent, and Golpo remembers that for the address.

  *Instructions.* Use only the text, not what the model knows of the book; do not guess what comes next; keep apart what happens, what someone says or believes, and what is a disguise; say "someone" rather than guess a name; an "I" is told in the third person, by name when the text gives it; the language of the text; plain sentences in the present tense, no headings, lists or opinions. Chapter: 100 to 150 words, ends with the situation at the end. Story so far: 150 to 250 words in the order in which things happened, not the order of telling. Person or place: at most 80 words, and it says so when the text does not tell.

  *People need more than passages.* In a story told by an "I" the name hardly occurs: "Holt" was in one paragraph of nine chapters he tells. For a person or place Golpo therefore sends the stored chapter summaries that contain the name as well as the passages, both only up to the place reached. This adds to D6. If the name occurs in neither, nobody is asked.

  *Long chapters* cut into three parts and joined lost some detail and gained no errors, so a context of 4,096 tokens works.

## Risks

- A summary that is wrong and sounds sure. D9 helps; the bar of 1.1 decides which models we recommend.
- A slow home server: a chapter can take minutes. Every request can be stopped, and leaving the screen does not lose a finished one.
- Reviewers of the stores ask for clear consent before text goes to an AI company. D4 is that consent.
- Book text belongs to its publisher. It goes only where the user sends it, and nowhere by default.
