/// The fixed rule: which of Golpo's own plugins a finished version never has
/// (open-store-plugins design D14; owner decision of 2026-12-27).
library;

/// Plugins of this repository that no finished version of Golpo, of either
/// edition, holds, lists, offers or installs from its bundle, whatever their
/// contact address, their policy review or the signing key says. They are
/// examples: development builds bundle them.
///
/// This is the only list. The app reads it here
/// (`BundledPluginIndex.offeredEntries`), and the tools that pack, sign and
/// check the bundled plugins read this very file (`neverReleased` in
/// tools/release/first-party-packages.mjs): keep the form
/// `const neverReleasedPluginIds = <String>{'id', ...};`.
///
/// The ids stay reserved for Golpo's own key (`BundledPluginIndex.ids`), so
/// nobody else can publish a plugin under one of them.
const neverReleasedPluginIds = <String>{'org.golpo.gutenberg'};
