/// Step registry for the domain steps of `golpo_core`.
///
/// The registry lives in the shared `golpo_bdd` package (so the plugin host
/// package's domain suite uses the same one); this re-export keeps the step
/// files here importing `registry.dart`.
library;

export 'package:golpo_bdd/golpo_bdd.dart'
    show ScenarioContext, StepDefinition, StepHandler, StepRegistry;
