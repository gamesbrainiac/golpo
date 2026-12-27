@locate-by-listening @domain
Feature: When Golpo listens
  A pause, the opened Text tab or a tap, and one recognition at a time.

  Scenario: Sleep timer
    Given the sleep timer is fading the sound or has just paused the book
    When the Text tab is showing
    Then no recognition starts

  Scenario: App leaves the foreground
    Given a recognition is running
    When the listener leaves the app or the screen goes off
    Then the recognition is cancelled and nothing changes

  Scenario: Seeking or playing on cancels
    Given a recognition that a pause started
    When the listener plays on, seeks or opens another book
    Then the recognition is cancelled and nothing changes
