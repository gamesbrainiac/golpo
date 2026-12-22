/// The route of the library-audiobook mode of the book detail screen (task
/// TXT-113 of add-companion-texts). Pure constants and a location helper.
library;

import 'package:golpo/shell/destinations.dart';

/// Path of the screen under the Library branch.
const libraryBookRoutePattern = 'book/:id';

/// Route name; the path parameter is `id`, the library book id.
const libraryBookRouteName = 'libraryBook';

/// The route location of the library book [id].
String libraryBookLocation(String id) =>
    '${AppRoutes.library}/book/${Uri.encodeComponent(id)}';
