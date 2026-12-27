# Spec Delta

## ADDED Requirements

### Requirement: Transfers with any-website access
For a plugin whose network permissions hold `*`, every transfer engine SHALL accept a file or redirect target on any host name that looks public. On every hop it SHALL keep the other rules of "Transfer network security": HTTPS on port 443, no IP literal, no local or single-label name, public addresses only, at most 5 redirects, and descriptor headers sent only to the file's own host.

#### Scenario: File on an unlisted host
- **WHEN** a plugin allowed `*` returns a file on a public host it does not name, and that host redirects to another public host
- **THEN** both hops are allowed and the descriptor's headers go only to the first host

#### Scenario: Local targets refused with any-website access
- **WHEN** a file of a plugin allowed `*` redirects to a single-label name, a `.local` name, an IP literal, port 8443 or a host at a private address
- **THEN** the hop is refused and no connection is made to it

### Requirement: Secret links with any-website access
A file whose address carries a registered secret SHALL stay within its own registrable domain also for a plugin whose network permissions hold `*`.

#### Scenario: Secret link stays in its domain
- **WHEN** a file URL of a plugin allowed `*` carries a registered key and redirects to a host of another registrable domain
- **THEN** the hop is refused before a request is sent
