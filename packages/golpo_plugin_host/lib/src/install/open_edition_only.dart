/// Which of Golpo's own plugins only the open edition has
/// (complete-book-details design D8; owner decision of 2026-12-30).
library;

/// Plugins that Golpo Open offers and the store edition neither holds, lists
/// nor offers. Golpo Open does not install them by itself either, at the first
/// start or after an update: the user does, after the consent screen
/// (`BundledPluginPackage.onlyOnRequest`).
///
/// This is the only list. The app reads it here
/// (`BundledPluginIndex.offeredEntries`), and the tools that pack and check
/// the bundled plugins read this very file (`openEditionOnly` in
/// tools/release/first-party-packages.mjs): keep the form
/// `const openEditionOnlyPluginIds = <String>{'id', ...};`.
///
/// The ids are reserved for Golpo's own key in both editions
/// (`BundledPluginIndex.ids`), so nobody else can publish a plugin under one
/// of them. In the store edition a package that Golpo signed still installs
/// from a file or a link.
const openEditionOnlyPluginIds = <String>{'org.golpo.audnexus'};
