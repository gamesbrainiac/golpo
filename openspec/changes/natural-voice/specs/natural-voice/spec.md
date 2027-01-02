# natural-voice

## ADDED Requirements

### Requirement: The natural voice is the default

Golpo SHALL read English summaries with the natural voice when it is on the device and the device can keep up, unless the listener chose the voice of the device. In every other case it SHALL use the voice of the device.

#### Scenario: A summary is read with the natural voice

- **WHEN** the natural voice is on the device and the listener taps "Read aloud" on an English summary
- **THEN** the natural voice reads it from the first sentence to the last

#### Scenario: A summary in another language

- **WHEN** the listener taps "Read aloud" on a summary that is not in English
- **THEN** the voice of the device reads it and Golpo does not offer the natural voice

#### Scenario: The listener prefers the voice of the device

- **WHEN** the listener chooses "This device's voice" in Settings
- **THEN** every summary is read with the voice of the device and no download is offered

### Requirement: The natural voice is asked for once

Golpo SHALL download the natural voice only after a question that names its size and where it comes from, SHALL read with the voice of the device until it is there, and SHALL let the listener remove it.

#### Scenario: The first reading asks

- **WHEN** the listener taps "Read aloud" for the first time and the natural voice is not on the device
- **THEN** Golpo names the size and the source of the natural voice and downloads nothing before the listener agrees

#### Scenario: Reading does not wait for the download

- **WHEN** the listener agreed to the download and it is not finished
- **THEN** the voice of the device reads the summary at once

#### Scenario: A no is remembered

- **WHEN** the listener answered with "Use this device's voice"
- **THEN** the next summary is read with the voice of the device without a question

### Requirement: A weak device falls back

When the natural voice cannot keep up or fails, Golpo SHALL go on with the voice of the device at the next sentence and SHALL say so once.

#### Scenario: The device is too slow

- **WHEN** making two sentences in a row takes nearly as long as reading them
- **THEN** the voice of the device goes on with the next sentence and Golpo says once that this device is too slow for the natural voice

#### Scenario: The voice cannot be loaded

- **WHEN** the natural voice fails before the first sentence
- **THEN** the voice of the device reads the summary from the beginning

### Requirement: Reading stops at once

"Stop reading", a call, lost headphones and the play button SHALL silence the natural voice as they silence the voice of the device, also while a sentence is being made.

#### Scenario: Stopped while a sentence is being made

- **WHEN** the listener taps "Stop reading" before the first sentence is heard
- **THEN** nothing is heard afterwards and the book goes on if it was playing
