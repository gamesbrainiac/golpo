# Spec Delta

## ADDED Requirements

### Requirement: Your own AI server
The user SHALL be able to enter the address of an AI server, an optional token and a model, to test the connection, and to remove all of it again. Without this, no summary SHALL be offered and nothing SHALL be sent.

#### Scenario: A server on the home network
- **WHEN** the user enters `http://192.168.1.20:11434/v1`, leaves the token empty and tests the connection
- **THEN** the models of that server are listed to choose from

#### Scenario: Plain HTTP to the internet is refused
- **WHEN** the user enters an `http` address that leads outside the home network
- **THEN** nothing is sent and the user is told that this address needs HTTPS

#### Scenario: The token goes to no other address
- **WHEN** the user changes the host of a server that has a token
- **THEN** the token is removed and the new host receives none

#### Scenario: Wrong token
- **WHEN** the server refuses the token
- **THEN** the user is told so, and the message does not contain the token

### Requirement: An AI company instead of a server of one's own
The user SHALL be able to choose a company (OpenAI, Anthropic, Google Gemini, Groq) in place of a server of their own. For a company only a key and a model are entered; its address is fixed in Golpo and is always HTTPS. The key SHALL go only to that company's address: it stays with the source it was entered for, and a source switched to SHALL receive neither it nor the consent. Giving the same source another company or address SHALL remove both. The question before text is sent SHALL name the company. An error from the company SHALL be told in plain words without its response.

#### Scenario: A company needs only a key
- **WHEN** the user chooses a company and enters a key
- **THEN** no address is asked for, the key goes only to the address of the company, and the models that can chat are listed to choose from

#### Scenario: The key goes to no other provider
- **WHEN** the user switches from a company with a key to another provider
- **THEN** the key and the consent stay with the first source and the new provider receives neither

#### Scenario: The question names the company
- **WHEN** the user is asked to agree to send text to a company
- **THEN** the question before text is sent names the company

#### Scenario: The company refuses the request
- **WHEN** the company answers that there were too many requests or no credit is left
- **THEN** the user is told so in plain words and the message contains neither the key nor the answer

### Requirement: Anthropic through its own API
For Anthropic, Golpo SHALL use the company's own Messages API with the user's key, under the same rules as for every other company. Only a complete answer SHALL become a summary, and the text SHALL be sent at most once for each request.

#### Scenario: A summary from Anthropic
- **WHEN** Anthropic is set up with a key and a model and a summary is asked for
- **THEN** the instruction and the text go to its Messages API with the key, and the text of the answer is the summary

#### Scenario: Anthropic gives no complete answer
- **WHEN** Anthropic declines to answer or stops at the limit
- **THEN** there is no summary and the user is told which of the two it was

### Requirement: Answers that arrive piece by piece
Golpo SHALL ask an AI server and a company for the answer as a stream, and SHALL end a request whose answer has begun when nothing arrives for about five minutes. Before the answer begins, a server of the user's own SHALL have the whole time limit of the request, and a company about ten minutes without any sign of life. An answer that did not come to its end SHALL NOT be shown or stored, not even in part. An answer that is whole SHALL be used also when the server leaves the connection open after it. A long thinking before the answer SHALL neither be kept nor count towards the size of the answer. A server that does not stream SHALL work as well. The limits for time and size, the consent and the rules for redirects and for what is never logged SHALL hold for a stream too.

#### Scenario: The connection breaks without a word
- **WHEN** a part of the answer has come and then nothing more arrives
- **THEN** the request ends long before its time limit, there is no summary and the user is told

#### Scenario: A server that reads for a long time
- **WHEN** a server of the user's own sends nothing for a long time before its first word
- **THEN** Golpo waits for it, up to the time limit of the request

#### Scenario: An answer without its end
- **WHEN** the server reports an error in the middle of its answer, or the connection ends there
- **THEN** there is no summary, not even of the part that came, and the user is told

#### Scenario: A server that does not stream
- **WHEN** the server answers in one piece, or refuses to stream
- **THEN** the summary is made all the same

### Requirement: Permission for the home network
Where the system of the device asks whether Golpo may reach the home network, Golpo SHALL explain why before the system asks. When the system reports that this was refused, the user SHALL be told so with a way to the system settings, and not that the server was not found. Where the system does not report it, the message SHALL name both reasons.

#### Scenario: Explained before the system asks
- **WHEN** the user tests the connection to a server in the home network and the system wants a permission for it
- **THEN** Golpo explains why before the system asks and before anything is connected to

#### Scenario: Not now
- **WHEN** the user answers the explanation with "Not now"
- **THEN** the system does not ask, nothing is connected to and nothing is saved

#### Scenario: A refusal is not a missing server
- **WHEN** the user refuses the permission of the system
- **THEN** the user is told that Golpo may not reach the home network, with a way to the system settings

#### Scenario: A refusal that the system does not report
- **WHEN** the server cannot be reached and the system does not say whether it refused
- **THEN** the user is told both possible reasons, with a way to the system settings

### Requirement: Consent before text is sent
Before the first request to an address the user SHALL see which text is sent to which address and agree to it. Text, answers and tokens SHALL never appear in a log or a backup.

#### Scenario: First summary with a new address
- **WHEN** the user asks for a summary for the first time with this address
- **THEN** no text is sent until the user has agreed

### Requirement: Summaries of what was heard
For a book with an attached text the user SHALL be able to get a summary of a chapter, of the story so far, of a character and of a place. Only text up to the furthest place heard SHALL be used.

#### Scenario: Story so far without spoilers
- **WHEN** the user has heard up to the middle of chapter 6 and asks for the story so far
- **THEN** no text after that place is sent

#### Scenario: A name that has not occurred
- **WHEN** the user asks about a character whose name does not occur in the text heard so far
- **THEN** the user is told so and no request is sent

#### Scenario: A chapter longer than the model can read
- **WHEN** a chapter does not fit the context size
- **THEN** it is summarised in parts and the summary covers the whole chapter

#### Scenario: The server cut the text off
- **WHEN** the server reports that it read far less than was sent
- **THEN** no summary is shown and the user is told to raise the context size of the server

#### Scenario: Asked again
- **WHEN** the user asks for the same summary again and has not listened further
- **THEN** the stored one is shown without a request

#### Scenario: Listened further
- **WHEN** a summary was made and the user has listened further since
- **THEN** it is still shown, says how far it reaches and that there is more since then, and a new one is made only when the user asks for it

#### Scenario: A book without a text
- **WHEN** a book has no attached text
- **THEN** no summary is offered and the user is told that a text is needed

#### Scenario: A book that was begun before
- **WHEN** the user opens Recap for a book whose position is known and of which no played audio up to there is recorded
- **THEN** the user is asked once whether they have heard everything up to that chapter, and only after a yes does the text before it count as heard

### Requirement: Honest labels
Every summary SHALL say that an AI made it and that it can be wrong, and SHALL name the model and how far in the book it reaches.

#### Scenario: Label of a summary
- **WHEN** a summary of the story so far is shown
- **THEN** it names the model, the chapter it reaches and that it can be wrong

### Requirement: Reading a summary aloud
The user SHALL be able to have a summary read aloud by a voice of the device, offline and without a voice shipped by Golpo.

#### Scenario: The book goes on afterwards
- **WHEN** a summary is read aloud while the book is playing
- **THEN** the book pauses, and plays on when the summary ends

### Requirement: Summaries ahead of time
If the user has switched it on, Golpo SHALL summarise finished chapters while the device charges on an unmetered network. It SHALL be off by default. It SHALL work only with an HTTPS address or a server on the device itself, and SHALL be switched off when the server is removed or replaced by another.

#### Scenario: A recap after a long break
- **WHEN** the switch is on and chapters 1 to 5 were summarised while charging
- **THEN** the story so far up to chapter 5 is made from the stored summaries

#### Scenario: Not while on battery
- **WHEN** the device is not charging
- **THEN** no summary is made ahead of time

#### Scenario: Not over plain HTTP
- **WHEN** the switch is on, the device charges and the server has an `http` address in the home network
- **THEN** nothing is sent ahead of time, and the settings say that this needs an HTTPS address

### Requirement: People and places found by Golpo
For a book with an attached text Golpo SHALL find the people and places in the text heard so far by itself and list them, so that the user can ask about one without typing a name. Only names that occur in the text heard SHALL be listed.

#### Scenario: People and places are listed without typing
- **WHEN** the story so far is made
- **THEN** the people and places of the chapters heard are listed, each with a line that says who or what it is

#### Scenario: A name from later in the book
- **WHEN** the model names someone who does not occur in the text heard so far
- **THEN** that name is not listed

#### Scenario: One person with several names
- **WHEN** the text heard calls one person "Jonathan" and "Mr. Harker" and the model joins them
- **THEN** the list has one entry for that person

#### Scenario: The names cannot be read
- **WHEN** the model answers with names that Golpo cannot read
- **THEN** the summary of the chapter is kept and no name is made up

### Requirement: Models with a large context
The user SHALL be able to choose a context size of up to 1,000,000 tokens.

#### Scenario: A context of a million tokens
- **WHEN** the user chose 1,000,000 tokens and a chapter fits
- **THEN** the chapter is sent in one request and is not cut into parts

### Requirement: Several AI sources
The user SHALL be able to save several AI sources and choose the one that is used for all books. A key, a consent, its withdrawal, the model, the context size and "Prepare while charging" SHALL belong to one source and never be used for another, also when two sources have the same address. Golpo SHALL NOT change to another source by itself. Removing a source SHALL delete its key first, and when it was in use none SHALL be in use until the user chooses one.

#### Scenario: Another source is chosen
- **WHEN** two sources are saved and the user chooses the other one
- **THEN** the next summary of any book is made with it, and the first one keeps its key

#### Scenario: Each source needs its own consent
- **WHEN** the user chooses a source they have not agreed to send text to
- **THEN** Golpo asks before any text is sent to it

#### Scenario: The source in use cannot be reached
- **WHEN** the source in use cannot be reached and another one is saved
- **THEN** the user is told so and nothing is sent to the other one

#### Scenario: The server set up before is kept
- **WHEN** Golpo is updated with a server already set up
- **THEN** it is the source in use, with its key, model, context size and consent

### Requirement: The story so far from the whole text
The user SHALL be able to choose, for an AI source, that the story so far is made from the whole text heard instead of the chapter summaries. The option SHALL be off by default and SHALL say that it takes longer and can cost more.

#### Scenario: Off by default
- **WHEN** the user has not turned the option on
- **THEN** the story so far is made from the chapter summaries

#### Scenario: The whole text fits
- **WHEN** the option is on and the text heard fits the context size
- **THEN** the story so far is made from that text in one request, and no text after the furthest place heard is sent

#### Scenario: The whole text does not fit
- **WHEN** the option is on and the text heard does not fit the context size
- **THEN** the story so far is made from the chapter summaries and the user is told so
