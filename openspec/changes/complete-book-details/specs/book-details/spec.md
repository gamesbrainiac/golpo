# Spec Delta

## ADDED Requirements

### Requirement: Details of a book
The library SHALL keep for each book the narrators, series and number, description, publisher, release date, language and ISBN when they are known, and for every one of them whether it came from the user, the file or a plugin.

#### Scenario: Details from the file are kept
- **WHEN** a file whose tags name a narrator and a series is imported
- **THEN** the details of the book show both and name the file as their source

### Requirement: Filling missing details
A plugin's value SHALL only fill a field that is empty. It SHALL never replace a value from the user or the file, and SHALL never fill a field that the user has cleared.

#### Scenario: Only gaps are filled
- **WHEN** a sure match offers a narrator and a publisher for a book whose narrator the user has edited
- **THEN** the publisher is filled and the narrator stays

#### Scenario: Another edition is not applied by itself
- **WHEN** a match has the same title and author but a length more than 2 percent away from the audio
- **THEN** nothing is filled and the match is offered for the user to choose

#### Scenario: A cleared field stays empty
- **WHEN** the user has cleared the description of a book and a sure match offers one
- **THEN** the description stays empty

#### Scenario: A source without lengths fills no narrator
- **WHEN** a sure match without a length offers an author and a narrator for a book that lacks both
- **THEN** the author is filled and the narrator is offered for the user to choose

### Requirement: Finding details for books in the library
The user SHALL be able to look for missing details of one book, of a selection and of the whole library. The search SHALL run only when the user starts it, SHALL be possible to stop and SHALL say beforehand what is sent to which source.

#### Scenario: Several books at once
- **WHEN** the user starts "Find missing details" for three books and one has no match
- **THEN** the two others are filled or offer their matches, and the user is told that nothing was found for the third

#### Scenario: Stopped search
- **WHEN** the user stops a search through the library
- **THEN** no further book is looked up and the details found so far stay

#### Scenario: A source that needs a sign-in
- **WHEN** a source needs a sign-in the user has not made
- **THEN** the other sources are still asked and the user is told where to sign in

### Requirement: Details of a removed plugin
The system SHALL keep the details and covers that a plugin filled when that plugin is removed, and SHALL offer in the question before the removal to remove them too, off by default and with the number of books. The user's own values and those from the files MUST stay in both cases.

#### Scenario: The details stay
- **WHEN** the user removes a plugin that filled details and leaves the switch off
- **THEN** the books keep those details

#### Scenario: The details go with the plugin
- **WHEN** the user removes a plugin that filled details of 3 books and turns the switch on
- **THEN** its details and covers are gone from those 3 books, and values from the user and from the files are still there
