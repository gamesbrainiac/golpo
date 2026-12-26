@search-to-listen @domain
Feature: From a search to listening
  The whole way a credit title takes: search, book details, a credit spent after
  a confirmation, the download, playing while it downloads, completion and the
  hand-off to the library. Fake plugins stand in for the stores.

  The first three scenarios run now on the real search coordinator, acquisition
  controller, download manager, book source and player over fakes. They join
  what the specs of unified-search, book-acquisition and downloads decide
  one by one, and so repeat none of their scenarios (the sheet that cannot be
  skipped, the single-use token, the double tap, Wi-Fi and storage rules, the
  hand-off failures and the Live Activity stay where they are). A position
  reached while a book is still downloading is not promised to survive, so no
  scenario checks one; no book is in the library before the hand-off.

  The scenarios tagged @wip @SRD-402 run the same journey through the app's own
  screens against the fake range server (host, tablet, iOS simulator), the ones
  tagged @SRD-403 add the faults and the ones tagged @SRD-404 the spending
  security. The task that builds them gives them the layer tag they need.

  Scenario: A credit title found in a search is acquired once and queued
    Given the enabled account plugin "Credit Store" using the fixture "credit-store"
    And the journey's search plugin "Credit Store" offers "Dracula" by "Bram Stoker" for 1 credit
    When the user searches for "dracula" in the journey
    Then the journey's result "Dracula" from "Credit Store" is badged "1 credit"
    When the user taps the journey's result "Dracula"
    And the user opens the details of "Dracula" from "Credit Store"
    And the user taps "Use 1 credit"
    Then the confirmation is shown for "Dracula" from "Credit Store" costing 1 credit
    And the plugin "Credit Store" receives no acquire call
    When the user confirms the confirmation
    Then the plugin "Credit Store" receives exactly 1 acquire call
    And the acquisition audit log records "completed" for "Dracula"
    And the detail message reads "Added to downloads"
    When the journey's download of "Dracula" is queued in the download manager with 3 files
    Then the journey's library holds no book
    And the journey's queue holds "Dracula" once, waiting for its first file

  Scenario: Listening starts while the rest downloads and the library stays empty
    Given the enabled account plugin "Credit Store" using the fixture "credit-store"
    And the user opened the details of "Dracula" from "Credit Store"
    And the user tapped "Use 1 credit" and confirmed
    And the journey's download of "Dracula" is queued in the download manager with 3 files
    When file 1 of the journey's download completes
    Then the journey's download offers file 1 to play
    And the journey's library holds no book
    When the user plays the journey's "Dracula" from its first file
    Then the journey's player plays file 1 of a download in progress
    And the journey's library holds no book
    And the journey's download of "Dracula" is still in the queue
    And no hand-off to the library was requested in the journey

  Scenario: The finished book reaches the library once and playback moves to it
    Given the enabled account plugin "Credit Store" using the fixture "credit-store"
    And the user opened the details of "Dracula" from "Credit Store"
    And the user tapped "Use 1 credit" and confirmed
    And the journey's download of "Dracula" is queued in the download manager with 3 files
    And file 1 of the journey's download completes
    And the user played the journey's "Dracula" from its first file
    When the remaining files of the journey's download complete
    Then the journey's library holds "Dracula" once with the source "Credit Store" and its 3 files in order
    And the journey's queue shows "Dracula" as added to the library
    And the journey's player goes on from the library copy at the same position
    And the plugin "Credit Store" receives exactly 1 acquire call

  @wip @SRD-402
  Scenario: The journey runs on the host against the fake range server
    When the host runs the journey with a fake credit plugin and the fake range server
    Then the journey passes with the book found, confirmed, downloaded, played while downloading and in the library

  @wip @SRD-402
  Scenario: The journey runs on the connected tablet
    When the owner runs the journey on the connected Android tablet
    Then the run prints its passing result line

  @wip @SRD-402
  Scenario: The journey runs on the iOS simulator
    When the journey runs on an iOS simulator
    Then the run prints its passing result line

  @wip @SRD-403
  Scenario: The process is killed in the middle of the journey
    When the process dies while the title downloads and the app launches again
    Then the download goes on from its part file and the library ends with one book for the title

  @wip @SRD-403
  Scenario: The link expires in the middle of the journey
    When a link of the title expires while it downloads
    Then the descriptor is refreshed, the download goes on and the library ends with one book for the title

  @wip @SRD-403
  Scenario: Wi-Fi is lost in the middle of the journey
    When Wi-Fi is lost while the title downloads and comes back
    Then the entry waits and then goes on by itself and the library ends with one book for the title

  @wip @SRD-403
  Scenario: The disk is full in the middle of the journey
    When the device runs out of space while the title downloads
    Then the entry waits for storage, nothing is added to the library until it finishes and no credit is spent again

  @wip @SRD-403
  Scenario: Sign-in expires in the middle of the journey
    When the plugin's sign-in has expired when a link must be refreshed
    Then the entry shows the sign-in fix and goes on after sign-in, with no second spend and one library book for the title

  @wip @SRD-404
  Scenario: No spend path calls acquire without a confirmation
    When every code path that can reach a plugin's acquire is exercised
    Then each of them needs a confirmation record and none calls acquire without one

  @wip @SRD-404
  Scenario: Hostile plugin fixtures cannot affect other sources or downloads
    When hostile plugin fixtures answer searches, details, acquisitions and descriptors
    Then other sources keep their results and other downloads keep their state and files
