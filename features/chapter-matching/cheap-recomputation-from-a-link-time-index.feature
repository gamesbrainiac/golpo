@chapter-matching @domain
Feature: Cheap recomputation from a link-time index
  Word offsets are indexed once at link time, rebuilt with the cache and cheap to use.

  @wip @TXT-316
  Scenario: Index built at link time
    When a text is linked
    Then the word-offset index exists before the Text tab first opens and no parsing happens on open

  @wip @TXT-316
  Scenario: Index rebuilt after cache loss
    When the converted cache is rebuilt from the stored file
    Then the index is rebuilt with it and the estimate gives the same results as before

  @wip @TXT-317
  Scenario: Audio is unaffected
    When a 100,000-word chapter plays with the Text tab open in the performance test
    Then each recomputation stays within 1 millisecond and audio output shows no underruns or position drift
