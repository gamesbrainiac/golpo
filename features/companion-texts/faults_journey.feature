@companion-texts @tooling
Feature: A fault around a companion text while the audiobook plays
  The journey of app/integration_test/companion_text_faults_test.dart in the
  real app: "Dracula" plays, and one thing about its text breaks. Every time the
  listener is told what is the matter, no half file and no lost text is left,
  and the sound goes on, which is measured. The specs describe each rule in its
  own scenario; these join them with the sound and so carry the extra tag.

  It runs here on the host, through
  app/test/e2e/companion_text_faults_journey_test.dart, with a pretend player.
  The kill is a new app over the database and files as they were at that moment.
  On a device it is `make e2e-android ONLY=companion-text-faults`
  (docs/device-tests.md), run by hand.

  @extra
  Scenario: The process is killed while a text downloads and while it is prepared
    When the process dies twice on the way to a companion text and the app launches again
    Then nothing is linked before the text is whole, every byte is fetched once and the audiobook ends with one text

  @extra
  Scenario: The converted text is deleted while the audiobook plays
    When the converted cache of the linked text is deleted, with the Text tab open and closed
    Then the text is made again from its stored file without a request and the link is as before

  @extra
  Scenario: The plugin is removed while its text downloads over a good one
    When the plugin is removed while its text downloads in place of a linked one
    Then the download is cancelled without a half file and the linked text is as before

  @extra
  Scenario: A corrupt file arrives in place of a good text
    When the text that should replace a linked one arrives damaged, then cut short, and then as a web page
    Then all three are refused and the linked text is as before

  @extra
  Scenario: The measuring of the sound sees an interruption
    When the listener pauses the audiobook while its sound is measured
    Then the measuring reports the interruption
