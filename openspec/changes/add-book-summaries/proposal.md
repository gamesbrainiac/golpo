# Proposal

## Why

Who was that again? What happened before the long break? A listener cannot leaf back as a reader can. The owner asked on 2026-12-29 for summaries of a character, a place, a chapter and the story so far, which can also be heard, made by an AI model for books that have their text attached.

Small models that run on a phone were tried the same day and make too many mistakes about the plot (design.md). The owner therefore decided to begin with the listener's own AI: "start with local AI in other words, URL + token auth".

## What Changes

- **Your own AI server**: in Settings the user enters an address, an optional token and a model. It works with every server that speaks the OpenAI-compatible chat API, such as Ollama and LM Studio, on the home network or behind HTTPS.
- **Four summaries** in a Recap tab beside Cover and Text: this chapter, the story so far, a character, a place. They use only the text up to where the user has listened.
- **Read aloud** with the voices of the device. No voice is shipped.
- **Ahead of time**, if the user switches it on: finished chapters are summarised while the device charges, so that a recap is ready after a long break.
- **AI companies** with the user's own key come next, on the same base.
- **A model on the device** comes last, and only if a trial shows that it is good enough.

Nothing of this is on until the user sets it up.

## Capabilities

### New Capabilities

- `book-summaries`: connecting an AI of the user's own, the summaries, what is sent, and reading them aloud.

## Out of scope

- An AI service run or paid for by Golpo.
- Signing in with a Claude subscription: Anthropic does not allow it in other apps. Signing in with a ChatGPT plan was looked at and dropped by the owner (design D18).
- Books without an attached text, and making a text from the audio.
- A free conversation about the book.
- AI access for plugins.
