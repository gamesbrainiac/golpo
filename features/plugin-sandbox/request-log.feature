@plugin-sandbox @domain
Feature: Every request of a plugin is logged
  The author of a plugin that does not work sees what was asked, what came
  back and why it failed. The entries hold no secrets, are bounded and change
  nothing for the plugin.

  Scenario: Successful request is logged
    Given a requesting plugin that may contact "api.example.org"
    And "https://api.example.org/books" answers with status 200 and 1200 bytes
    When its search fetches "https://api.example.org/books?q=emma"
    Then its log has one request entry from Golpo: "GET" "https://api.example.org/books?q=emma"
    And the request entry has status 200, 1200 bytes, a duration and the entry point "search"

  Scenario: Each redirect hop is logged
    Given a requesting plugin that may contact "api.example.org" and "cdn.example.org"
    And "https://api.example.org/old" redirects a request to "https://cdn.example.org/new"
    And "https://cdn.example.org/new" answers with status 200 and 10 bytes
    When its search fetches "https://api.example.org/old"
    Then request entry 1 of 2 is "https://api.example.org/old" with status 302
    And request entry 2 of 2 is "https://cdn.example.org/new" with status 200

  Scenario: Request made by the host is logged
    Given a requesting plugin that may contact "cdn.example.org"
    When Golpo loads the cover "https://cdn.example.org/cover.jpg" that its search result names
    Then its log has one request entry from Golpo: "GET" "https://cdn.example.org/cover.jpg"
    And the request entry has the purpose "cover"

  Scenario: Host missing from the manifest
    Given a requesting plugin that may contact "api.example.org"
    When its search fetches "https://cdn.example.net/list"
    Then its log has one request entry from Golpo: "GET" "https://cdn.example.net/list"
    And the request entry says that nothing was sent
    And the request entry says "cdn.example.net is missing from permissions.network"

  Scenario: Request timed out
    Given a requesting plugin that may contact "api.example.org"
    And "https://api.example.org/slow" accepts the connection and never answers
    When its search fetches "https://api.example.org/slow"
    Then its log has one request entry from Golpo: "GET" "https://api.example.org/slow"
    And the request entry says that the time ran out while waiting for the answer, with the seconds waited

  @wip @NRL-103
  Scenario: Key in a request is hidden
    Given a requesting plugin that may contact "api.example.org"
    And the user typed a key in its settings
    And its detailed request log is on
    When its search sends that key as a header and as a query value
    Then the request entry shows "[redacted]" in both places
    And the key is nowhere in its log or the export of it

  @wip @NRL-102
  Scenario: Download link stays private
    Given a requesting plugin that may contact "cdn.example.org"
    When a book of it is downloaded from "https://cdn.example.org/dl/one.mp3" with the query "token=" and a sentinel
    Then the request entry names the host "cdn.example.org" and the parameter "token"
    And the sentinel is nowhere in its log or the export of it

  @wip @NRL-103
  Scenario: Body kept only while detailed
    Given a requesting plugin that may contact "api.example.org"
    And "https://api.example.org/page" answers with a page that begins "Once upon a time"
    When its search fetches the page with the detailed request log off and then on
    Then only the second request entry holds headers and the text "Once upon a time"

  @wip @NRL-103
  Scenario: Sign-in body never kept
    Given a requesting plugin that may contact "api.example.org"
    And its detailed request log is on
    When it exchanges a sign-in code at "https://api.example.org/token"
    Then the request entry has no request body and no response body

  @wip @NRL-103
  Scenario: Detailed log ends by itself
    Given a requesting plugin that may contact "api.example.org"
    And "https://api.example.org/page" answers with a page that begins "Once upon a time"
    And its detailed request log is on
    When 24 hours have passed and its search fetches the page
    Then the request entry holds neither headers nor bodies
    And the switch of the detailed request log shows off

  Scenario: Requests do not push out messages
    Given a requesting plugin that may contact "api.example.org"
    When its search logs "the one message" and then makes 2000 different requests
    Then "the one message" is still in its log
    And its log holds 500 request entries
