/// Runner helpers for the tests of `golpo_core`. The runner itself lives in
/// the shared `golpo_bdd` package; this re-export keeps existing imports
/// working.
library;

export 'package:golpo_bdd/golpo_bdd.dart'
    show discoverFeatureFiles, findRepoRoot;
