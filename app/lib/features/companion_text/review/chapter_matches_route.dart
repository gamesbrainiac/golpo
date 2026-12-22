/// The route of the Review chapter matches screen (add-companion-texts task
/// 3.9): a child of the library book route, so going back returns to the
/// book.
library;

import 'package:golpo/features/book_detail/library_book_route.dart';

/// Path under the book route.
const chapterMatchesRoutePath = 'chapter-matches';

/// Route name; the path parameter is `id`, the library book id.
const chapterMatchesRouteName = 'chapterMatches';

/// The route location of the Review chapter matches screen of book [id].
String chapterMatchesLocation(String id) =>
    '${libraryBookLocation(id)}/$chapterMatchesRoutePath';
