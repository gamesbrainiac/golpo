# Spec Delta

## ADDED Requirements

### Requirement: Any-website access in the SDK
`golpo-plugin validate` SHALL accept the network permission `*` from `apiVersion` `1.3` and refuse it below with the app's error. The mock host SHALL apply the app's rules for `*`: a request to a public host that the manifest does not name is answered from a fixture. It MUST NOT reach the real network, and a request without a fixture SHALL fail the test. Without `*` an undeclared host SHALL still be refused.

#### Scenario: Validate accepts any website on API 1.3
- **WHEN** the author runs `golpo-plugin validate` on a manifest with `apiVersion` `1.3` and the network permission `*`
- **THEN** the manifest is valid

#### Scenario: Validate refuses any website on API 1.2
- **WHEN** the author runs `golpo-plugin validate` on a manifest with `apiVersion` `1.2` and the network permission `*`
- **THEN** the output shows `manifest.invalid-permission` and says that `apiVersion` 1.3 is needed

#### Scenario: Mock host answers an unlisted host from a fixture
- **WHEN** a plugin with the network permission `*` fetches a recorded URL on a host it does not name
- **THEN** it receives the recorded answer and no network connection is attempted

#### Scenario: Unrecorded request still fails with any-website access
- **WHEN** a plugin with the network permission `*` fetches a URL without a fixture
- **THEN** the test fails naming the request and no network connection is attempted
