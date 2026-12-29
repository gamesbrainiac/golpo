@locate-by-listening @domain
Feature: When Golpo listens
  Play, a pause and the opened Text tab, and one recognition at a time.

  Scenario: Sleep timer
    Given the sleep timer is fading the sound or has just paused the book
    When the Text tab is showing
    Then no recognition starts

  Scenario: App leaves the foreground
    Given a recognition is running
    When the listener leaves the app or the screen goes off
    Then the recognition is cancelled and nothing changes

  Scenario: Seeking cancels
    Given a recognition that a pause started
    When the listener seeks or opens another book
    Then the recognition is cancelled and nothing changes

  Scenario: Playing on lets it go on
    Given a recognition that a pause started
    When the listener plays on before it has an answer
    Then it goes on, no second one starts beside it, and the place is found

  Scenario: Play and pause pressed quickly
    Given the book plays and the Text tab is showing
    When the listener presses pause and play several times within a second each
    Then one recognition runs, after the last press
