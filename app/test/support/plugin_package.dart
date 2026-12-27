/// Builds and signs `.golpo` packages for the app's tests. The builders live
/// in `tools/plugin-fixtures` (a dev-only package the app does not list as a
/// dependency): re-exported by path, like `performance_budget.dart`.
library;

export '../../../tools/plugin-fixtures/lib/package_signer.dart'
    show
        TestSigningKey,
        signPackageAgain,
        signRevocationList,
        signedPackageEntries;
export '../../../tools/plugin-fixtures/lib/zip_builder.dart' show buildZip;
