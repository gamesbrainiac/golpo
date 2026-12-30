# Spec Delta

## ADDED Requirements

### Requirement: Audnexus is offered in the open edition only
Golpo Open SHALL offer the Audnexus plugin on Android and on iPhone, and SHALL NOT install it by itself, neither at the first start nor after an update nor when the built-in plugins are restored. The store edition SHALL NOT offer it, and a package of the store edition MUST NOT contain it. A copy that the user installed before SHALL stay the only one and keep its settings. When Golpo's own newer version meets a copy that another publisher signed, the refusal SHALL say how to change to Golpo's copy and that the settings are lost.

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

#### Scenario: Golpo's update for an Audnexus of another publisher
- **WHEN** Golpo Open has a newer Audnexus than the installed copy, which is signed by another key, and the user updates it
- **THEN** the update is refused with "This update is from a different publisher: it is Golpo's own, and the installed plugin is not. To change to it, remove the installed plugin first and then install Golpo's. The settings of the installed plugin are lost.", and the installed copy and its settings are unchanged

#### Scenario: Store edition without Audnexus
- **WHEN** the store edition starts, even if its list of plugins named Audnexus
- **THEN** Audnexus is neither installed nor offered

#### Scenario: Packages of both editions
- **WHEN** the built packages of both editions are checked, for Android and for iPhone
- **THEN** the open ones hold the Audnexus package and the store ones do not

#### Scenario: Audnexus in a store package
- **WHEN** the Audnexus package is put into a store build for Android or for iPhone
- **THEN** the check of the built package fails and names the plugin
