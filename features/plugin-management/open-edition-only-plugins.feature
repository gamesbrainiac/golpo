@plugin-management @domain
Feature: Audnexus is offered in the open edition only
  Golpo Open offers Audnexus and never installs it by itself. The store
  edition does not have it.

  Scenario: First start of Golpo Open with Audnexus
    Given a fresh installation of Golpo Open
    When Golpo Open launches
    Then LibriVox and Open Library are installed
    And Audnexus is offered and not installed

  Scenario: Audnexus is new in an update of Golpo Open
    Given an installation of Golpo Open from before it had Audnexus
    When Golpo Open launches
    Then Audnexus is offered and not installed
    And restoring the built-in plugins does not install Audnexus

  Scenario: Audnexus was installed from a file before
    Given an installation of Golpo Open from before it had Audnexus
    And the user installed Audnexus from a file and changed its region
    When Golpo Open launches
    Then there is one Audnexus, enabled and with the changed region

  Scenario: Store edition without Audnexus
    Given a fresh installation of the store edition
    And its list of plugins names Audnexus
    When the store edition launches
    Then Audnexus is neither installed nor offered
