/// The route of the plugin-result book detail screen (task SRD-209). Pure
/// constants so the Search providers can name it without importing the
/// screen.
library;

/// Path of the detail screen under the Search branch.
const pluginBookRoutePattern = 'book/:pluginId/:itemId';

/// Route name; path parameters are `pluginId` and `itemId`, `extra` is the
/// tapped `SearchResultVm` (the instant header).
const pluginBookRouteName = 'pluginBook';
