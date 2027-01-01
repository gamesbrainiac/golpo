# Summaries of your book: the Recap tab

Golpo can remind you what has happened in a book. It does this with an AI of your own. Nothing is sent anywhere until you set one up and agree.

This guide is for listeners. You do not need to know how to program.

## What the Recap tab does

Open a book in the player. Next to **Cover** and **Text** there is a third tab, **Recap**. It appears once you have set up an AI source (address and model). The book needs a companion text: summaries are made from the text. Without one, the tab tells you to add it.

The tab has three parts, from top to bottom:

- **Story so far.** A summary of everything you have heard, and of nothing that comes after. Tap "Write the summary" the first time, and "Bring up to date" later.
- **People and places.** Golpo finds them by itself, each with a line that says who or what it is. You do not type names. Tap a row for a short summary of that person or place. If someone is missing, tap "Someone missing?" and type the name.
- **Chapters.** The chapters you have heard, newest first. Each one says "Summary written" or "No summary yet". Tap a chapter to read its summary or to have it written.

**Read aloud.** Next to "Read all" and on every open summary is "Read aloud". It uses the voice of your phone. While it reads, the book is paused. The button then says "Stop reading". On Android, Golpo only uses a voice that works without the internet. If there is none for the language, it says so. On Android the screen stays on while it reads, and leaving the app or locking the screen ends the reading.

**No spoilers.** Golpo only uses text up to the place you have heard. It counts the audio that was really played, not the place you jumped to. If you are further in a book than Golpo has seen you listen, it asks once: "Have you heard everything up to ...?" With "No", only what you play from then on counts.

**Every summary says who wrote it.** It reads: "Written by an AI (model name) and can be wrong." It also says how far it reaches. Believe it the way you would believe a friend who half remembers the book.

**Prepare while charging.** This is a switch on the page of each AI source (see below). When it is on, Golpo writes summaries of chapters you have finished while the phone charges, so that a recap is ready sooner. It has limits:

- It works only with an `https` address, or a server on the phone itself. With a plain `http` address the switch cannot be turned on.
- It works only while the app is alive: open on the screen or playing. Nothing is made once the app is closed. Android or iOS may stop it a little after you leave Golpo, and it goes on the next time.
- It needs a charger and a network without a data limit. A phone hotspot does not count.
- It only handles books you have begun and not finished.
- On iPhone, "Test connection" must have succeeded once before.

## Where to set it up

Open **Settings**, then **AI summaries**. Enter the address of your AI, and a token if it wants one. Tap **Test connection**, which saves what you typed, and choose a model. If you leave the page before that, Golpo asks whether to drop it. Under the address the page says who can read the text.

Golpo works with any AI that has an **OpenAI-compatible** address. That is a way for programs to talk to an AI which many of them understand, Ollama and LM Studio among them. Golpo has no AI of its own and offers none.

## A server on a computer at home (Ollama or LM Studio)

You run an AI program on a computer at home. Your phone talks to it over the home Wi-Fi. The book text goes to your own computer and nowhere else.

The computer needs enough memory for the model (see "Which models" below). The phone and the computer must be on the same network.

### What you need to know first

- **The address.** On the computer the server is at `localhost`. The phone cannot use that. You need the number address of the computer in your home network, for example `192.168.1.20`. Your router or the computer's network settings show it.
- **It must end in `/v1`.** Both programs speak the same language under `/v1`. Golpo's example is `http://192.168.1.20:11434/v1`.
- **The model's name.** After a successful "Test connection", "Model" shows a list from the server: choose one. If the server has no list, type the name exactly as the server writes it.
- **The context size.** This is how much text the model reads at once. Golpo assumes 4,096 tokens (about 3,000 words of English) and splits longer chapters into parts. The field is called "Text the model reads at once". You may choose a larger size, **but only if the server is set to the same one.** A server set to less cuts the text off without saying so, and the summary then misses the end. If the server reports how many tokens it read, and that is far fewer than Golpo sent, Golpo tells you to raise the context on the server. Not every server reports it.

### Ollama

Steps from the Ollama documentation (<https://docs.ollama.com/faq>), read on 2027-01-01. Check them there, because they change.

1. Install Ollama on the computer, and download a model with `ollama pull`, for example `ollama pull gemma4:26b`.
2. Make Ollama listen on the network. By default it listens only on the computer itself. Set the variable `OLLAMA_HOST` to `0.0.0.0:11434`:
   - macOS app: in a terminal run `launchctl setenv OLLAMA_HOST "0.0.0.0:11434"`, then restart the Ollama application.
   - Linux with systemd: run `systemctl edit ollama.service` and add under `[Service]` the line `Environment="OLLAMA_HOST=0.0.0.0:11434"`. Then run `systemctl daemon-reload` and `systemctl restart ollama`.
   - Windows: quit Ollama from the taskbar, open the editor for environment variables for your account, create or edit `OLLAMA_HOST`, and start Ollama again.
3. Set the context size with the variable `OLLAMA_CONTEXT_LENGTH`, for example `8192`. Ollama's default is 4,096. The documentation shows only `OLLAMA_CONTEXT_LENGTH=8192 ollama serve`; setting it for the macOS app, for systemd or on Windows works the same way as in step 2, but that is not written in the documentation. Choose the same size in Golpo.
4. In Golpo: address `http://192.168.1.20:11434/v1` (with your computer's number), leave the token empty, tap "Test connection", choose the model.

### LM Studio

Steps from the LM Studio documentation (<https://lmstudio.ai/docs/developer>), read on 2027-01-01.

1. Install LM Studio and download a model.
2. Start the server: in the **Developer** tab, turn on "Start server". On the command line it is `lms server start`. The documentation's examples use port 1234, so the address is likely `http://192.168.1.20:1234/v1`.
3. Turn on **"Serve on Local Network"**, so that other devices can reach the server. (The command line has `lms server start --bind 0.0.0.0`.) The documentation recommends turning on authentication when you do this.
4. Load the model with the context length you want. The load settings are per load, and can be saved as the defaults of the model. With the command line the flag is `--context-length`. Choose the same size in Golpo.
5. The model's name is the identifier of LM Studio. `lms ls` lists the models on disk. You can set your own with `lms load <model> --identifier="my-model-name"`.
6. Authentication is off by default. From LM Studio 0.4.0 you can turn it on and create a token under "Manage Tokens" in the server settings. Golpo has a field "Token (optional)" and sends it as `Authorization: Bearer`. Its documentation does not say clearly whether the `/v1` addresses accept such a token, so try it with "Test connection".

### Your home server has no password

- **Ollama has no password.** Once it listens on `0.0.0.0`, everyone on your home network can use it, guests on your Wi-Fi included. Its documentation says the local API needs no authentication. Do it only on a network you trust.
- **A plain `http` address can be read by others on that network**, both the book text and a token. Golpo says so beside the address. Use `http` only at home. On another Wi-Fi a different device can have the same address, and would receive your text. Use an `https` address if you can.
- Because of this, "Prepare while charging" is not available over plain `http`.

### The phone asks for permission

- **iPhone.** The first time, iOS asks whether Golpo may find devices on your local network. Golpo explains this first ("Let Golpo reach your home network?"). Golpo only connects to the address you typed and searches for no other device. If you said no, allow "Local Network" in the iOS settings for Golpo.
- **Android.** Golpo does not ask today. If Golpo cannot reach the server, check in the system settings of Golpo whether "Nearby devices" is allowed.

## An address on the internet

An AI that runs somewhere else works too, if its address is OpenAI-compatible. Golpo treats every address the same.

- The address must begin with `https`. Golpo refuses a plain `http` address outside your home network.
- Some call the token an API key. Enter it under "Token (optional)".
- The text and the token go to that address over the internet. Whoever runs the AI there can read them, and Golpo cannot see or limit what happens with them.
- **It may cost money there.** A chapter is read twice: once for its summary and once for its names. With "Prepare while charging" that happens for every chapter you finish.
- If the model reads more text at once, choose a larger size under "Text the model reads at once". The choices go up to 1,000,000 tokens.

## Several sources, and choosing one

You can save several sources, for example two computers, or two models on the same one. Tap **Add another source**. Each one has its own name, address, token, model, context size and consent. A token or a consent belongs to one source only and is never used for another.

**All your books use the one source you choose**: tap "Use for all books". Golpo never switches to another source by itself. If none is in use, Golpo makes no summaries. Summaries you already have stay when you switch, with the model that wrote them on their label. "Make it again" uses the source in use now.

If you change the address of a source, its token, consent and model are removed, because they belonged to the old address. To keep them, add another source instead. "Remove this source" deletes its token.

## What is sent, where and when

**Before the first request to an address, Golpo asks** ("Send text to this address?"). Your answer holds for that source and every book with a text. Tap "Not now" and nothing is sent. You can read it again with "See what is sent" and take it back with "Withdraw consent".

**What is sent**, only to the source you chose:

- the passages of the book that are needed, and only up to where you have listened;
- for people and places, the names Golpo found with a line about each, and the name you ask about;
- the instruction that says what to do with them.

**What is never sent:** the title, the author, file names, your library, your position in the book, and anything you have not heard yet. Golpo does not write book text, requests or answers into any log.

**When:** only when you ask for a summary, and with "Prepare while charging" also for chapters you have finished, under the conditions above. "Test connection" sends your token to the address you typed, and no book text.

**Kept on your phone.** Summaries are stored with the book and are not in a backup. Address, token and consent are in no backup. The token is in the secure storage of the phone and is not shown again.

Book text belongs to its publisher or author. It goes only where you send it.

## Which models we recommend

We tried models on a Mac (M1 Max, 32 GB) through Ollama, with 8 chapters of one book and 10 of another. We read 26 summaries for each model against the books.

| Model | Download | What we saw |
| --- | --- | --- |
| Gemma 4 26B (`gemma4:26b`) | 16 GB | **Recommended.** The plot was right, with a wrong detail now and then. About 10 seconds for a chapter. |
| Gemma 4 12B | 7.7 GB | Below our bar. Its story so far said that the wrong person was the detective. Use it only if your computer has too little memory, and expect mistakes. |
| Qwen 3.5 27B | 19 GB | The most detail, but it swaps people now and then. Not recommended. |
| gpt-oss 20B | 13 GB | Invents events. Not recommended. |

Any other model is **untested**. It may work well or badly. Every model makes mistakes, and the story so far inherits those of the chapter summaries. The AI label on each summary is there for that reason.

## When something fails

Golpo tells you what it thinks went wrong, and offers buttons such as "Try again" and "Open AI summaries". The usual causes:

| What you see | What to try |
| --- | --- |
| "The server could not be reached" | Is the server running? Is the phone on the same network? For Ollama, is `OLLAMA_HOST` set to `0.0.0.0`? Is the address the computer's number address and not `localhost`? A firewall on the computer may block the port; this guide does not cover firewalls. |
| "The server answered, but not at this path" or "does not understand" | The address must end in `/v1`. |
| "No server with this name was found" | Use the number address, such as `192.168.1.20`. |
| "Golpo is not allowed to connect to devices in your home network" | Allow "Local Network" (iPhone) or "Nearby devices" (Android) in the system settings of Golpo. |
| "The server did not read the whole text" | Raise the context size on the server, and choose the size it really has under "Text the model reads at once". |
| "The server does not know the model you chose" | Choose the model again. Did you delete it on the computer? |
| "The server did not accept the token" | Enter the token of this server again, or make a new one. |
| "too many requests, or that no credit is left" | Wait, then try again. If you pay for this AI, check your credit there. |
| "This needs an https address" (Prepare while charging) | Use an `https` address, or ask for each summary yourself. |
| The server takes minutes | Normal on a slow computer. You can stop a request with "Stop". It goes on when you leave the page. |
| The tab is missing | Set up a source with an address and a model, and add a companion text to the book. |
| "Nothing to sum up yet" | Listen a few minutes, or to the end of a chapter, then come back. |
| "Golpo is not sure which chapters of the text belong to what you have heard" | Use "Check the chapters". |

## What we have tried, and what not

- **Tried:** the Recap tab on an Android tablet with Gemma 4 26B on Ollama in the home network ([the note](device-tests.md#summaries-with-a-real-server)). That was the first version, in which people and places were still typed in.
- **Not tried on a device yet:** an iPhone, LM Studio, an address on the internet, "Read aloud", "Prepare while charging" and the names Golpo finds by itself. Automated tests cover the app's side of them.
- **From documentation only:** the setup steps above, as Ollama and LM Studio described them on 2027-01-01. Their pages did not tell us about firewalls, the exact label of LM Studio's context length, or how to change its port.
