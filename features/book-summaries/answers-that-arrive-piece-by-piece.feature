@book-summaries
Feature: Answers that arrive piece by piece
  Golpo asks for the answer as a stream, so that it notices a connection that broke, and shows it only when it is whole.

  @domain
  Scenario: The connection breaks without a word
    When a part of the answer has come and then nothing more arrives
    Then the request ends long before its time limit, there is no summary and the user is told

  @domain
  Scenario: A server that reads for a long time
    When a server of the user's own sends nothing for a long time before its first word
    Then Golpo waits for it, up to the time limit of the request

  @domain
  Scenario: An answer without its end
    When the server reports an error in the middle of its answer, or the connection ends there
    Then there is no summary, not even of the part that came, and the user is told

  @domain
  Scenario: A server that does not stream
    When the server answers in one piece, or refuses to stream
    Then the summary is made all the same
