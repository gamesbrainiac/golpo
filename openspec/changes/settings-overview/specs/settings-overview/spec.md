# settings-overview

## ADDED Requirements

### Requirement: The Settings tab is an overview

The Settings tab SHALL show one row per section, each with an icon of its own, its name and a line with its state, in the groups General, Text and summaries, Getting books and Your data. It SHALL show no explanations and no controls. A section the platform or the edition does not have SHALL be left out.

#### Scenario: Every section has a row with its own icon

- **WHEN** the listener opens the Settings tab
- **THEN** each section of the edition has one row with its name and an icon that no other row has

#### Scenario: The overview fits large text

- **WHEN** the text size is 200 percent
- **THEN** every name and state line is readable in full and every row opens its page

### Requirement: A row says how its section is set

The line under a section's name SHALL say the current state and SHALL follow a change at once. It SHALL never show a key, a token or an address. When the state cannot be read, the line SHALL be left out and the row SHALL still open its page.

#### Scenario: The state follows a change

- **WHEN** the listener turns "Download over Wi-Fi only" off on the Downloads page and goes back
- **THEN** the Downloads row says that downloads also use mobile data

#### Scenario: A problem shows in the row

- **WHEN** Golpo can no longer open the watched folder
- **THEN** the Watched folder row says so in words

#### Scenario: A state that cannot be read does not block the page

- **WHEN** the state of a section cannot be read
- **THEN** its row shows no line and a tap opens its page

### Requirement: Each section has its own page

A tap on a row SHALL open the page of that section with the explanations and controls it had before, and going back SHALL lead to the overview at the same place. A link from elsewhere in the app to a section SHALL open that page.

#### Scenario: Open a section and go back

- **WHEN** the listener scrolls down, opens Backup and goes back
- **THEN** the overview stands where it was

#### Scenario: A link opens the section's page

- **WHEN** the listener taps "Open AI summaries" in the Recap tab
- **THEN** the AI summaries page is open and going back from there does not skip the overview

### Requirement: Overview and page side by side

On a wide window the overview and the open page SHALL stand side by side and the row of the open page SHALL be marked. Resizing the window or turning the device SHALL keep the open page.

#### Scenario: A tap changes the page beside the list

- **WHEN** the window is wide and the listener taps Plugins
- **THEN** the Plugins page shows beside the list and its row is marked as selected

#### Scenario: Turning the device keeps the page

- **WHEN** the Downloads page is open beside the list and the window becomes narrow
- **THEN** the Downloads page is open alone and going back shows the overview

### Requirement: Screen reader use of the overview

A row SHALL be one button that says its name and its state, and a group's name SHALL be a heading.

#### Scenario: A row is read as one button

- **WHEN** a screen reader reaches the Downloads row
- **THEN** it says the name and the state as one button, and nothing about the icon
