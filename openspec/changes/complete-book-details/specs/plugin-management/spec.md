# Spec Delta

## ADDED Requirements

### Requirement: Audnexus is offered in the open edition only
Golpo Open SHALL offer the Audnexus plugin on Android and on iPhone, and SHALL NOT install it by itself, neither at the first start nor after an update nor when the built-in plugins are restored. The store edition SHALL NOT offer it, and a package of the store edition MUST NOT contain it. A copy that the user installed before SHALL stay the only one and keep its settings.

#### Scenario: First start of Golpo Open with Audnexus
- **WHEN** Golpo Open starts for the first time
- **THEN** LibriVox and Open Library are installed, and Audnexus is offered and not installed

#### Scenario: Audnexus is new in an update of Golpo Open
- **WHEN** an installation of Golpo Open is updated to a version that has Audnexus
- **THEN** Audnexus is offered and not installed, also after the built-in plugins are restored

#### Scenario: Installing Audnexus asks first
- **WHEN** the user taps Install on Audnexus in "Add plugin" of Golpo Open
- **THEN** the consent screen is shown, and the plugin is installed and enabled only after the user accepts it

#### Scenario: Audnexus was installed from a file before
- **WHEN** Golpo Open is updated to a version that has Audnexus, and the user had installed the plugin from a file
- **THEN** there is one Audnexus, enabled as before and with its settings

#### Scenario: Store edition without Audnexus
- **WHEN** the store edition starts, even if its list of plugins named Audnexus
- **THEN** Audnexus is neither installed nor offered

#### Scenario: Packages of both editions
- **WHEN** the built packages of both editions are checked, for Android and for iPhone
- **THEN** the open ones hold the Audnexus package and the store ones do not

#### Scenario: Audnexus in a store package
- **WHEN** the Audnexus package is put into a store build for Android or for iPhone
- **THEN** the check of the built package fails and names the plugin
