# Spec Delta

## MODIFIED Requirements

### Requirement: Declared network permissions
The manifest SHALL declare `permissions.network` as a list of exact host names, single-level wildcard host names (`*.example.com`) or the entry `*`, which means any public website. The entry `*` MAY stand alone or beside other entries and SHALL be accepted only in a manifest whose `apiVersion` is `1.3` or later. IP literals, `localhost`, public-suffix wildcards (`*.com`, `*.co.uk`), other uses of `*` (`**`, `*.*`, `*x`) and entries with schemes, ports or paths MUST be rejected. An empty list means no network access. A sign-in domain MUST always name a host.

#### Scenario: Exact and wildcard domains accepted
- **WHEN** a manifest declares network permissions `librivox.org` and `*.archive.org`
- **THEN** validation passes and both entries are recorded in the plugin's allowlist

#### Scenario: Over-broad wildcard rejected
- **WHEN** a manifest declares network permission `*.com`
- **THEN** validation fails with error `manifest.invalid-permission` naming `*.com`

#### Scenario: IP literal rejected
- **WHEN** a manifest declares network permission `192.168.1.10`
- **THEN** validation fails with error `manifest.invalid-permission` naming `192.168.1.10`

#### Scenario: Any website accepted on API 1.3
- **WHEN** a manifest with `apiVersion` `1.3` declares network permissions `*` and `api.example.org`
- **THEN** validation passes and both entries are recorded in the plugin's allowlist

#### Scenario: Any website refused below API 1.3
- **WHEN** a manifest with `apiVersion` `1.2` declares network permission `*`
- **THEN** validation fails with error `manifest.invalid-permission` naming `*` and saying it needs API 1.3

#### Scenario: Look-alikes of any website refused
- **WHEN** a manifest with `apiVersion` `1.3` declares network permission `**`, `*.*`, `*x` or `*.co.uk`
- **THEN** validation fails with error `manifest.invalid-permission` naming that entry

#### Scenario: Any website is not a sign-in domain
- **WHEN** a manifest with `apiVersion` `1.3` and the `account` capability declares network permission `*` and sign-in domain `*`
- **THEN** validation fails with error `manifest.invalid-permission` for the sign-in domain
