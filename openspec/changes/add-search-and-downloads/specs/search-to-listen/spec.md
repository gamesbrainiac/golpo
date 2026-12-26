# Spec Delta

## Purpose

Defines the whole way from a search to listening, run through the unified search, the book detail screen and acquisition, the download manager and the player with fake plugins and the fake range server. It decides nothing new: every requirement below collects a decision of `unified-search`, `book-acquisition` or `downloads` and states what must hold when those parts are joined. The device runs of this journey and its faults (tasks 4.2 to 4.4) are scenarios of the same capability.

## ADDED Requirements

### Requirement: A credit title reaches the library through one confirmed spend
Searching for a title offered for a credit, opening its details and using the credit SHALL show the host confirmation naming the title, the plugin and the cost before `acquire` is called, SHALL call `acquire` once for one confirmation, and SHALL enqueue the download of the validated descriptor without asking to spend again. The search badge SHALL NOT decide the action or the cost: both come from the details.

#### Scenario: A credit title found in a search is acquired once and queued
- **WHEN** the user searches for a title a plugin offers for 1 credit, opens its details, taps "Use 1 credit" and confirms
- **THEN** the sheet named the title, the plugin and the cost before `acquire` was called, `acquire` was called once, the attempt is recorded as completed and the download is queued with the validated descriptor

### Requirement: Listening can start before the download ends
Once the first file of a title is complete the player SHALL be able to play it while the later files transfer. A title that is still downloading SHALL NOT be in the library: no book exists there until the hand-off. A position reached while a title is still downloading is not promised to survive; this requirement makes no statement about it.

#### Scenario: Listening starts while the rest downloads and the library stays empty
- **WHEN** the first file of a queued title is complete and the user plays it
- **THEN** the player plays that file as a download in progress, the library holds no book and no hand-off was requested

### Requirement: The finished title reaches the library once
When every file is complete and verified the title SHALL be handed to the library once with its source recorded, and playback of it SHALL go on from the library copy at the same position. The whole journey SHALL have spent one credit.

#### Scenario: The finished book reaches the library once and playback moves to it
- **WHEN** the remaining files of the title being played complete
- **THEN** the library holds the book once with the plugin as its source and the files in order, the entry is finished, playback continues from the library copy at the same position and `acquire` was called once in the whole journey

### Requirement: The journey runs against the fake range server on every platform
The journey SHALL run through the app's own screens with the fake plugins and the fake range server on the host, on the connected Android tablet and on the iOS simulator, each with a passing result line, and SHALL not need the internet.

#### Scenario: The journey runs on the host against the fake range server
- **WHEN** the host runs the journey with a fake credit plugin and the fake range server
- **THEN** the journey passes with the book found, confirmed, downloaded, played while downloading and in the library

#### Scenario: The journey runs on the connected tablet
- **WHEN** the owner runs the journey on the connected Android tablet
- **THEN** the run prints its passing result line

#### Scenario: The journey runs on the iOS simulator
- **WHEN** the journey runs on an iOS simulator
- **THEN** the run prints its passing result line

### Requirement: Faults on the way never duplicate a book or a spend
A process kill, an expired link, a lost Wi-Fi connection, a full disk and an expired sign-in during the journey SHALL each end with the title recovered or waiting for the fix `downloads` names, with at most one library book for the title and no second spend.

#### Scenario: The process is killed in the middle of the journey
- **WHEN** the process dies while the title downloads and the app launches again
- **THEN** the download goes on from its part file and the library ends with one book for the title

#### Scenario: The link expires in the middle of the journey
- **WHEN** a link of the title expires while it downloads
- **THEN** the descriptor is refreshed, the download goes on and the library ends with one book for the title

#### Scenario: Wi-Fi is lost in the middle of the journey
- **WHEN** Wi-Fi is lost while the title downloads and comes back
- **THEN** the entry waits and then goes on by itself and the library ends with one book for the title

#### Scenario: The disk is full in the middle of the journey
- **WHEN** the device runs out of space while the title downloads
- **THEN** the entry waits for storage, nothing is added to the library until it finishes and no credit is spent again

#### Scenario: Sign-in expires in the middle of the journey
- **WHEN** the plugin's sign-in has expired when a link must be refreshed
- **THEN** the entry shows the sign-in fix and goes on after sign-in, with no second spend and one library book for the title

### Requirement: No spend path skips the confirmation
No path from the app to a plugin's `acquire` SHALL exist without a confirmation record for that call, and a hostile plugin SHALL NOT affect another source, another title's download or another spend attempt.

#### Scenario: No spend path calls acquire without a confirmation
- **WHEN** every code path that can reach a plugin's `acquire` is exercised
- **THEN** each of them needs a confirmation record and none calls `acquire` without one

#### Scenario: Hostile plugin fixtures cannot affect other sources or downloads
- **WHEN** hostile plugin fixtures answer searches, details, acquisitions and descriptors
- **THEN** other sources keep their results and other downloads keep their state and files
