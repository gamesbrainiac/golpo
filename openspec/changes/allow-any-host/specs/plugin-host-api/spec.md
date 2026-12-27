# Spec Delta

## ADDED Requirements

### Requirement: Fetch with any-website access
For a plugin whose network permissions hold `*`, `host.fetch` and cover downloads SHALL accept any host name that looks public: at least two labels, and no special-use or local-only last label. Only HTTPS on port 443 SHALL be allowed, with no user info and no IP literal in any spelling.

#### Scenario: Unlisted public host reached
- **WHEN** a plugin allowed `*` fetches `https://x7.cdn-of-the-day.net/file`
- **THEN** the promise resolves with the response status, headers and body

#### Scenario: Unsafe address forms refused with any-website access
- **WHEN** a plugin allowed `*` fetches a single-label name, a `.local` name, `localhost`, an IP literal, a URL with user info, or a URL with port 8443
- **THEN** each promise rejects with `network` reason `domain-not-allowed` and no DNS lookup or connection is made

#### Scenario: Plain HTTP refused with any-website access
- **WHEN** a plugin allowed `*` fetches `http://example.net/`
- **THEN** the promise rejects with `network` reason `insecure-scheme`

### Requirement: Addresses and redirects with any-website access
For such a plugin every resolved address MUST be public, at most 5 redirects SHALL be followed with every hop checked, and a redirect to another host SHALL carry only the safe headers and no request body, as for every plugin (add-plugin-runtime, "Fetch redirect and address safety"). A development build's exemption for its own store SHALL apply only to a host that the plugin names.

#### Scenario: Private address refused with any-website access
- **WHEN** a plugin allowed `*` fetches a host name that resolves to `192.168.1.1`
- **THEN** the promise rejects with `network` reason `address-not-allowed` and no connection is made

#### Scenario: Redirect to an unlisted host drops credentials
- **WHEN** a plugin allowed `*` sends `Authorization` to a server that redirects to another public host
- **THEN** the redirect is followed and the redirected request carries no `Authorization` header

#### Scenario: Redirect to a private address refused with any-website access
- **WHEN** a plugin allowed `*` fetches a URL that redirects to a host resolving to `10.0.0.5`
- **THEN** the promise rejects with `network` reason `address-not-allowed` and that host receives no request

### Requirement: Samples with any-website access
For a plugin whose network permissions hold `*`, the host SHALL download a sample itself under the rules of "Fetch with any-website access", within a size and time limit, and SHALL give the audio player only the downloaded file. The file SHALL be deleted when the sample ends.

#### Scenario: Sample at a private address refused
- **WHEN** a plugin allowed `*` gives a sample whose host resolves to `192.168.1.1`
- **THEN** no connection is made and the sample is unavailable
