@plugin-host-api @domain
Feature: Sign-in callback address per flavour
  host.auth.callbackUrl is unique to the app flavour and the plugin, so two
  installed flavours never receive each other's callbacks.

  @wip @PLG-423
  Scenario: Open flavour callback
    Given the app runs in the "open" flavour
    And an account plugin with the id "org.example.store"
    When the plugin reads the callback address
    Then it reads "golpo-open-plugin://callback/org.example.store"

  @wip @PLG-423
  Scenario: Callback for another plugin is ignored
    Given an account plugin "A" with an open sign-in sheet
    When the sheet reaches the callback address of plugin "B"
    Then the sheet does not complete
    And plugin "A" receives no callback address
