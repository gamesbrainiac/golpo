import 'package:golpo_bdd/golpo_bdd.dart';

import '../steps/steps.dart';

/// Runs the `@domain` scenarios owned by `golpo_core` (see `domainSuiteOf`).
void main() =>
    runDomainSuite(suite: DomainSuite.core, registry: buildDomainRegistry());
