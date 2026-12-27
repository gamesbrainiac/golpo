## ADDED Requirements

### Requirement: Requests in the activity log
The activity log screen SHALL show request entries, let the user narrow the list to requests or to failed requests, open one entry with all its details, and copy or export them. It SHALL offer the detailed log switch and say that headers and contents may hold personal data. A request counts as failed when it was refused, got no usable answer or got a status of 400 and up; a cancelled one does not.

#### Scenario: Failed requests only
- **WHEN** the user narrows a log of ten requests and three messages to failed requests, of which there are two
- **THEN** exactly those two are listed

#### Scenario: Entry opened in full
- **WHEN** the user opens a request entry at 320 points and 200 % text
- **THEN** address, status, duration and cause are readable without cutting, and a screen reader reads them in that order

#### Scenario: Export with a warning
- **WHEN** the user exports a log that holds contents from the detailed log
- **THEN** Golpo first says that it may hold personal data, and the file holds every entry shown

### Requirement: Activity log stands still and can be cleared
New entries SHALL NOT move the list while the user is scrolled into it. The screen SHALL let the user clear the log of the plugin after a confirmation; its settings and the logs of other plugins stay.

#### Scenario: Log cleared
- **WHEN** the user clears the activity log of a plugin and confirms
- **THEN** its messages and request entries are gone
