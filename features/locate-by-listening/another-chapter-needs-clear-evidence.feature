@locate-by-listening @domain
Feature: Another chapter needs clear evidence
  A wrong suggestion is worse than none.

  Scenario: Words that stand in a third chapter too
    Given audio chapter 1 is matched to text chapter 1, and text chapters 2 and 3 tell the same
    When listening hears words of both
    Then no other chapter is suggested
