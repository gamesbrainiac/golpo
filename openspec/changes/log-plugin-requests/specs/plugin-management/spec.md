## ADDED Requirements

### Requirement: Requests in the activity log
The activity log screen SHALL show request entries, let the user narrow the list to requests or to failed requests, open one entry with all its details, and copy or export them. It SHALL offer the detailed log switch and say that headers and contents may hold personal data.

#### Scenario: Failed requests only
- **WHEN** the user narrows a log of ten requests and three messages to failed requests, of which there are two
- **THEN** exactly those two are listed

#### Scenario: Entry opened in full
- **WHEN** the user opens a request entry at 320 points and 200 % text
- **THEN** address, status, duration and cause are readable without cutting, and a screen reader reads them in that order

#### Scenario: Export with a warning
- **WHEN** the user exports a log that holds contents from the detailed log
- **THEN** Golpo first says that it may hold personal data, and the file holds every entry shown
