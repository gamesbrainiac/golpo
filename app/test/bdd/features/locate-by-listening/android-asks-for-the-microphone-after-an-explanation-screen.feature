# Generated copy of features/locate-by-listening/android-asks-for-the-microphone-after-an-explanation-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: Android asks for the microphone after an explanation
  Android wants the permission although Golpo gives it only the book's file.

  Scenario: Golpo explains before Android asks
    Given an Android device that needs the microphone permission for its speech recognition
    When the listener turns the switch on
    Then Golpo explains why Android asks for the microphone, and Android's question comes only after a yes

  Scenario: The explanation is answered with no
    Given Golpo's explanation of the microphone question is open
    When the listener answers the explanation with no
    Then the switch is off without a message, and Android has asked nothing
