# Tasks

## 1. Groundwork

- [x] 1.1 Lead: try larger models as a home server would run them (12B to 30B) on two public-domain novels, set the bar for a good summary, settle the instructions, and write which models we recommend into design.md (verify: the result is in design.md; model: opus; depends: none)
- [x] 1.2 Write the feature files for every scenario of this change and add the capability to `tools/trace/in-progress.txt` (verify: `make trace`; model: sonnet; depends: none)

## 2. Your own AI server

- [x] 2.1 Address rule and client after D1 to D3: private addresses only for plain HTTP, checked on the connected address, no redirects, limits on time and size, no token or text in errors and logs, guard test that no other part may use it (verify: `cd packages/golpo_core && fvm dart test -x fuzz test/summaries`; model: opus; depends: 1.2)
- [x] 2.2 Settings: address, token, model from the server's list, context size, test button, consent, remove; token in secure storage and not in backups; changing or removing the server cancels running requests and drops the model that was handed out (verify: `cd app && fvm flutter test test/features/settings`, goldens looked at; model: opus; depends: 2.1)
- [x] 2.3 Local network permission on iOS and Android with an explanation first, and a clear message when it was refused (verify: `cd app && fvm flutter test test/features/settings`; `make build-check`; model: opus; depends: 2.2)

## 3. Summaries

- [x] 3.1 Text up to the furthest place heard, chapter by chapter, and the passages for a name, after D5 and D6 (verify: `cd packages/golpo_core && fvm dart test -x fuzz test/summaries`; model: opus; depends: 1.2)
- [x] 3.2 Store summaries after D8, with a migration from schema version 10 (verify: `cd packages/golpo_core && fvm dart test -x fuzz test/library`; model: opus; depends: 1.2, complete-book-details/2.2)
- [x] 3.3 Make the four summaries after D6 and D19: instructions, thinking off, people from passages and chapter summaries, parts and joining, context size, cut-off check, stop, reuse; the consent is checked again before each part of a long text. SUM-303 checks for cancellation again right before a summary is stored (verify: `cd packages/golpo_core && fvm dart test -x fuzz test/summaries`; model: opus; depends: 1.1, 2.1, 3.1, 3.2)
- [x] 3.4 Lead: mockups for the owner to choose from: where the summaries are found and how they look (verify: the choice is in design.md; model: opus; depends: none)
- [x] 3.5 The Recap tab after D13, with the label of D9; turning `aiSummariesAvailable` on also needs a look at the route of the AI server page, which is registered today although the row is hidden (verify: `cd app && fvm flutter test test/features/player`, goldens looked at; model: opus; depends: 2.2, 3.3, 3.4)
- [ ] 3.6 Lead: try it with a real server from the tablet, the iPhone simulator and, for the home network permission, a real iPhone (the simulator has none): allow and refuse, with an IP address and a `.local` name, a refusal reversed in the settings, a server that is off, leaving the app while the question is open, the 60 second limit, a Wi-Fi proxy (verify: a dated note in docs/device-tests.md; model: opus; depends: 2.3, 3.5)

## 4. Aloud and ahead of time

- [x] 4.1 Read a summary aloud with the voice of the system on Android and iOS after D10 (verify: `cd app && fvm flutter test test/features/player`; `make build-check`; model: opus; depends: 3.5)
- [x] 4.2 Summaries ahead of time after D11 (verify: `cd app && fvm flutter test test/features/player`; model: opus; depends: 3.5)
- [x] 4.3 User guide: setting up Ollama and LM Studio, what is sent, which models we recommend; the landing page if the owner wants it (verify: `make check-docs`; model: sonnet; depends: 3.6)
- [x] 4.4 Show the Recap tab on the landing page (owner, 2026-12-31: "The landing page does not seem to be updated."): a section with real pictures of the tab, honest words about what is sent and where, and a question in the FAQ; the guide stays with 4.3 (verify: `make docs-site`; `cd app && fvm flutter test test/landing`, pictures looked at; publishing needs the owner; published on 2027-01-01 for the version with the first Recap tab; and again the same day with pictures and words for reading aloud, AI companies, several sources and names without typing; model: opus; depends: 7.3, 7.5)

## 5. AI companies

- [x] 5.1 Presets for OpenAI and other companies with a compatible API: only a key and a model, HTTPS only (verify: `cd app && fvm flutter test test/features/settings`; model: sonnet; depends: 3.5) (taken back by D25, see 7.8)
- [x] 5.2 Anthropic with an API key through its own Messages API (verify: `cd packages/golpo_core && fvm dart test -x fuzz test/summaries`; model: opus; depends: 3.5) (taken back by D25, see 7.8)
- [x] 5.3 DROPPED (owner, 2026-12-30: "Forget about ChatGPT then"; what was read is in D18): no "Sign in with ChatGPT". Summaries with a ChatGPT plan are not built; an own OpenAI key is 5.1 (verify: D18 in design.md; model: opus; depends: none) (the own OpenAI key it points to was taken back by D25, see 7.8)
- [x] 5.4 Left over from the reviews of 4.1 and 5.1: errors in the Recap tab give advice that fits the company in use, not a home server; headphones pulled out between "Stop reading" and the end of the pause of the book never let the book go on (verify: `cd app && fvm flutter test test/features/player`; `cd packages/golpo_core && fvm dart test -x fuzz test/summaries`; model: sonnet; depends: 4.1, 5.1) (taken back by D25, see 7.8: the part about companies; the part about headphones stays)

## 6. A model on the device

- [ ] 6.1 Lead: measure Gemma 4 on the tablet and the iPhone (quality against the bar, speed, memory, heat) and ask the owner whether to build it (verify: the result is in design.md; model: opus; depends: 1.1, 3.6)

## 7. Names without typing, large contexts, several sources (owner, 2027-01-01)

- [x] 7.1 Trial for D20 with Gemma 4 26B and one smaller model on two public-domain novels: names in the same request as the chapter summary or in a second one, the words of the instructions, the joining of several names, and the bar (no one from later in the book, main people of each chapter found, no wrong joins); a summary must not get worse (verify: the result and the final instructions are in design.md; model: opus; depends: none)
- [x] 7.2 Find, check, join and store the people and places after D20, with a migration to schema version 12 (verify: `cd packages/golpo_core && fvm dart test -x fuzz test/summaries test/library`; model: opus; depends: 7.1, 4.2)
- [x] 7.3 The Recap tab lists the people and places, with "Someone missing?" in place of the open field, and large text on a small phone (verify: `cd app && fvm flutter test test/features/player`, goldens looked at; model: opus; depends: 7.2)
- [x] 7.4 Context sizes up to 1,000,000 tokens after D21; also from the review of 5.2: say that an Anthropic key must be for one workspace, and test the words of a refusal by Anthropic in the Recap tab (verify: `cd packages/golpo_core && fvm dart test -x fuzz test/summaries`; `cd app && fvm flutter test test/features/settings test/features/player`; model: opus; depends: 5.2)
- [x] 7.5 Security: several AI sources after D22, with the move of the server set up before; the spec and scenario of 5.1 about switching change with it (verify: `cd app && fvm flutter test test/features/settings test/features/player`, goldens looked at; security review; model: opus; depends: 4.2, 5.2, 5.4, 7.4)
- [ ] 7.6 The story so far from the whole text as an option of an AI source, off by default, after D23, with a trial of its instruction (verify: `cd packages/golpo_core && fvm dart test -x fuzz test/summaries`; `cd app && fvm flutter test test/features/settings test/features/player`, goldens looked at; model: opus; depends: 7.2, 7.5)
- [x] 7.7 Answers as a stream: a connection that broke without a word is noticed after minutes and not only at the time limit of up to 3 hours; for both protocols, own servers and companies, with the limits, the consent and the cut-off check unchanged (verify: `cd packages/golpo_core && fvm dart test -x fuzz test/summaries`; model: opus; depends: 7.4, 7.5)
- [ ] 7.8 Remove the AI companies after D25: the code, the words, the specs, scenarios, tests and pictures of OpenAI, Anthropic, Gemini and Groq, keeping only what an OpenAI-compatible address of the user needs; the guide, the README and the landing page say the same (verify: no name of a company is left in `app/lib`, `packages/golpo_core/lib`, `features`, the guide and the landing page, apart from "OpenAI-compatible"; `cd packages/golpo_core && fvm dart test -x fuzz test/summaries`; `cd app && fvm flutter test test/features/settings test/features/player test/landing`, goldens looked at; model: opus; depends: 7.5, 7.7)
