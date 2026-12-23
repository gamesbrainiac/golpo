# Spec Delta

## MODIFIED Requirements

### Requirement: Settings schema
The manifest MAY declare a `settings` list. Each entry SHALL have a `key`, a `label` (at most 40 characters), a `type` from `string`, `boolean`, `enum`, `integer` and `secret`, a default value valid for its type, and for `enum` a list of options with labels. A `secret` setting SHALL have the default `""` (empty) and SHALL be allowed only in a manifest whose `apiVersion` is `1.1` or later. A `secret` setting holds a key the user types, such as a provider API key. A password the user signs in with MUST still go through the sign-in flow, so `password` and any other type not listed here are refused.

#### Scenario: Valid settings schema
- **WHEN** a manifest declares a setting `region` of type `enum` with options `us`, `uk`, `de` and default `us`
- **THEN** validation passes and the setting is available to the settings screen

#### Scenario: Default does not match type
- **WHEN** a manifest declares a setting of type `integer` with default `"ten"`
- **THEN** validation fails with error `manifest.invalid-setting` naming the setting key

#### Scenario: Password setting rejected
- **WHEN** a manifest declares a setting of type `password`
- **THEN** validation fails with error `manifest.invalid-setting` explaining that credentials must use sign-in

#### Scenario: Secret setting accepted on API 1.1
- **WHEN** a manifest with `apiVersion` `1.1` declares a setting `torboxApiKey` of type `secret` with default `""`
- **THEN** validation passes in the app and in the SDK

#### Scenario: Secret setting with a default value rejected
- **WHEN** a manifest declares a setting of type `secret` with default `"abc123"`
- **THEN** validation fails with error `manifest.invalid-setting` naming the setting key and saying a secret has no default

#### Scenario: Secret setting rejected on API 1.0
- **WHEN** a manifest with `apiVersion` `1.0` declares a setting of type `secret`
- **THEN** validation fails with error `manifest.invalid-setting` saying the type needs API 1.1
