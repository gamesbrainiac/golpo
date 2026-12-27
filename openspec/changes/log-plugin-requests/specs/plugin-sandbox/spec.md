## ADDED Requirements

### Requirement: Every request of a plugin is logged
The host SHALL write one entry to the plugin's activity log for every network request made for that plugin, including redirect hops, covers, samples, sign-in, downloads and requests refused before sending. The entry SHALL name the method, the address, the purpose, the status, the sizes and the duration.

#### Scenario: Successful request is logged
- **WHEN** a plugin's search fetches `https://api.example.org/books?q=emma` and gets status 200 with 1,200 bytes
- **THEN** the log has one entry from Golpo with GET, that address, status 200, 1,200 bytes, a duration and entry point `search`

#### Scenario: Each redirect hop is logged
- **WHEN** a fetch is redirected once and then answered
- **THEN** the log shows both addresses in order, with the status of each

#### Scenario: Request made by the host is logged
- **WHEN** Golpo loads the cover that a plugin's search result names
- **THEN** the plugin's log has an entry with the purpose cover

### Requirement: A failed request says why
An entry for a request that failed or was refused SHALL name the stage at which it ended and the rule, limit or network cause. The error that the plugin receives SHALL stay as it is.

#### Scenario: Host missing from the manifest
- **WHEN** a plugin fetches from `cdn.example.net`, which its manifest does not list
- **THEN** the entry says that nothing was sent and that `cdn.example.net` is missing from `permissions.network`

#### Scenario: Request timed out
- **WHEN** a server accepts the connection and never answers
- **THEN** the entry says that the time ran out while waiting for the answer, with the seconds waited

### Requirement: Request entries hold no secrets
Request entries SHALL pass the same redaction as every log entry. An entry for an audiobook or text file SHALL show the host, the file extension and the names of query parameters, and never the path or a query value.

#### Scenario: Key in a request is hidden
- **WHEN** a plugin sends a key the user typed in its settings as a header and as a query value
- **THEN** the entry and its export show `[redacted]` in both places

#### Scenario: Download link stays private
- **WHEN** a book is downloaded from an address with `token=<sentinel>`
- **THEN** the entry names the host and the parameter `token`, and the sentinel is nowhere in the log or its export

### Requirement: Detailed request log
The host SHALL offer a detailed log per plugin that is off at first and turns itself off after 24 hours. While on, entries of the plugin's own fetches SHALL also hold redacted headers and at most 2,000 characters of each text body. Bodies of sign-in, of requests carrying a secret, of binary content and of file transfers SHALL NOT be kept.

#### Scenario: Body kept only while detailed
- **WHEN** a plugin fetches the same page with the detailed log off and then on
- **THEN** only the second entry holds headers and the beginning of the answer

#### Scenario: Sign-in body never kept
- **WHEN** a plugin exchanges a sign-in code while the detailed log is on
- **THEN** the entry has no request or response body

#### Scenario: Detailed log ends by itself
- **WHEN** 24 hours have passed since it was turned on
- **THEN** new entries hold no headers or bodies and the switch shows off

### Requirement: Request entries are bounded
Request entries SHALL be bounded to the most recent 500 entries or 512 KB per plugin, apart from the plugin's own messages. Equal requests in a row SHALL be folded into one entry with a count. Logging SHALL NOT delay a request.

#### Scenario: Requests do not push out messages
- **WHEN** a plugin logs one message and then makes 2,000 different requests
- **THEN** the message is still in the log and 500 request entries remain
