@book-acquisition @domain
Feature: Automatic download after acquisition
  A verified acquisition enqueues the download at once; free and owned titles take
  the same path without a spend confirmation.

  @wip @SRD-214
  Scenario: Acquire then download
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the acquire call of "Mock Store" resolves with the status "owned"
    And the getDownload call of "Mock Store" succeeds with a valid descriptor
    And the user opened the details of "Dracula" from "Mock Store"
    When the user taps "Use 1 credit" and confirms
    Then a download of "Dracula" is enqueued with the validated descriptor
    And the detail message reads "Added to downloads"

  @wip @SRD-214
  Scenario: Download start fails after acquisition
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the acquire call of "Mock Store" resolves with the status "owned"
    And the getDownload call of "Mock Store" rejects with "network"
    And the user opened the details of "Dracula" from "Mock Store"
    When the user taps "Use 1 credit" and confirms
    Then the detail message reads "You own this title. Download will retry." with the action "Download now"
    And no spend confirmation is offered again

  @wip @SRD-214
  Scenario: Invalid descriptor
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the acquire call of "Mock Store" resolves with the status "owned"
    And the getDownload call of "Mock Store" returns an invalid descriptor
    And the user opened the details of "Dracula" from "Mock Store"
    When the user taps "Use 1 credit" and confirms
    Then no download is enqueued
    And the error is attributed to "Mock Store"
    And the acquisition audit log records "completed" for "Dracula"

  @wip @SRD-214
  Scenario: Free title skips the sheet
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the getDownload call of "Mock Store" succeeds with a valid descriptor
    And the user opened the details of "The Yellow Wallpaper" from "Mock Store"
    When the user taps "Download"
    Then no spend confirmation is shown
    And a download of "The Yellow Wallpaper" is enqueued with the validated descriptor
