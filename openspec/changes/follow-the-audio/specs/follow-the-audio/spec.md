# follow-the-audio

## ADDED Requirements

### Requirement: Speech data is asked for once

Golpo SHALL download the speech data of a language only after the listener agreed to a question that names its size and where it comes from. It SHALL follow "Download over Wi-Fi only", SHALL use the data only when its size and check sum are the expected ones, and SHALL let the listener remove it. The request SHALL carry nothing about the listener or the book.

#### Scenario: The question names the size and the source

- **WHEN** the listener turns on "Follow the audio" and the speech data is not on the device
- **THEN** Golpo names its size and its source and downloads nothing before the listener agrees

#### Scenario: Changed speech data is not used

- **WHEN** the downloaded speech data is not the expected file
- **THEN** it is deleted unopened and the listener can try again

#### Scenario: A language without speech data

- **WHEN** the text of a book is in a language Golpo has no speech data for
- **THEN** Golpo says so in place of the offer and the estimate stays

### Requirement: Maps are made while charging

With "Follow the audio" on, Golpo SHALL make maps by itself only while the device charges, is not hot and does not save power, for complete books with a linked text, the current book first. It SHALL go on where it stopped.

#### Scenario: The charger is pulled out

- **WHEN** the charger is pulled out while Golpo makes a map by itself
- **THEN** the work stops and goes on at the same place when the device charges again

#### Scenario: The app is closed in the middle

- **WHEN** the app is closed while a map is made and opened again
- **THEN** at most one minute of the work is done again

#### Scenario: A book that is not complete waits

- **WHEN** some files of a book are not on the device yet
- **THEN** no map is made for the missing files and nothing is downloaded for it

### Requirement: A map on request

The listener SHALL be able to start a map at once, also on battery, and to stop it. Golpo SHALL begin at the listener's place, so that following starts before the whole book is done.

#### Scenario: Following starts at the listener's place

- **WHEN** the listener asks for a map in the middle of a book on battery
- **THEN** the part from the listener's place on is made first and the text follows there while the rest is made

#### Scenario: The listener stops the work

- **WHEN** the listener stops a map
- **THEN** the work ends, what is done stays usable and it does not start by itself on battery

### Requirement: Only a fitting text gets a map

Golpo SHALL refuse a map when too few words of the text were heard, SHALL say so in plain words, and SHALL keep the estimate.

#### Scenario: The text of another book

- **WHEN** the linked text belongs to another book
- **THEN** no map is kept, Golpo says that text and audio do not fit, and the estimate stays

#### Scenario: One long file without chapters

- **WHEN** a book is one long file without chapters and its text has chapters
- **THEN** the map leads to the right chapter of the text at every time

### Requirement: The text follows the audio

Where a map exists, the Text tab SHALL mark the sentence being read while it follows, and SHALL lead from a place in the text to its time in the audio. It SHALL NOT listen with the system's recogniser or ask for a permission there.

#### Scenario: The mark moves with the narrator

- **WHEN** the audio of a mapped part plays and the text follows
- **THEN** the sentence being read is marked and the page moves before it leaves the screen

#### Scenario: Listen from a sentence

- **WHEN** the listener chooses to listen from a sentence of a mapped part
- **THEN** the audio continues at the start of that sentence

#### Scenario: No listening where a map exists

- **WHEN** the listener presses play or pause in a mapped part
- **THEN** the place comes from the map and the system's recogniser is not started

#### Scenario: A screen reader is not interrupted

- **WHEN** a screen reader is on and the text follows the audio
- **THEN** the change of the marked sentence is not announced

### Requirement: Differences between audio and text are shown honestly

Where the audio has a passage that the text does not have, Golpo SHALL mark nothing and say so quietly. Where the text has a passage that is not read, Golpo SHALL pass over it.

#### Scenario: The narrator reads something the text does not have

- **WHEN** the audio reaches a passage that is not in the text
- **THEN** no sentence is marked, a quiet line says that this part is not in the text, and following goes on after it

### Requirement: Maps belong to their book

A map SHALL go away with its book, its link or its text, and SHALL NOT be used after the audio or the text changed. The listener's own correction points SHALL stay and count again without a map. Words heard SHALL never be logged, sent or put in a backup.

#### Scenario: Another text is linked

- **WHEN** the listener links another text to a book that has a map
- **THEN** the old map is gone and the estimate uses the listener's own points again

#### Scenario: A backup holds no heard words

- **WHEN** the listener exports the library while a map is half done
- **THEN** the backup holds neither the map nor words that were heard
