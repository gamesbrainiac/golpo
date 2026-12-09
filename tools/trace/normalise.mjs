// Scenario names are the contract between OpenSpec specs and feature files.
// normaliseName(name) applies exactly this rule:
//   1. Unicode NFKC (folds non-breaking hyphens, full-width forms, ligatures).
//   2. Lowercase.
//   3. Every run of Unicode punctuation (\p{P}) or symbols (\p{S}) becomes one space.
//   4. Every run of whitespace collapses to one space.
//   5. Trim.
// So "Empty library." equals "empty  library", and "Tab state is kept" equals
// "tab-state is kept". Letters and digits (any script) are kept.
export function normaliseName(name) {
  return String(name)
    .normalize('NFKC')
    .toLowerCase()
    .replace(/[\p{P}\p{S}]+/gu, ' ')
    .replace(/\s+/gu, ' ')
    .trim();
}
