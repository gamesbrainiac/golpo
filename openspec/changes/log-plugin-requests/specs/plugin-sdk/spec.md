## ADDED Requirements

### Requirement: Request log in the test harness
The mock host of the SDK SHALL record a request entry with the same fields for every request of a plugin under test, and `golpo-plugin test` SHALL print the entries of a failed test.

#### Scenario: Missing fixture is explained
- **WHEN** a test fails because the plugin fetched an address without a fixture
- **THEN** the output lists the requests of that test in order, with the address that had no fixture

#### Scenario: Refused host is explained
- **WHEN** a test fails because the plugin fetched a host that is missing from `permissions.network`
- **THEN** the output names the host and says it is missing from `permissions.network`

#### Scenario: Secrets are hidden in the printed requests
- **WHEN** a test fails and the plugin's requests carry a token parameter, an Authorization header or a declared secret
- **THEN** the output shows each of them as redacted
